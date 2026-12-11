import Foundation
import UIKit
import WebKit

/// Owns one WKWebView per account. Each account has its own PERSISTENT
/// WKWebsiteDataStore keyed by the account UUID (iOS 17+), plus a desktop
/// user agent, so muse.ai serves the real desktop UI — Spaces, Library,
/// everything — just like the Mac app.
///
/// The persistent store is the source of truth for the login: WebKit writes
/// cookie rotations to disk itself, the moment the server sends them. The
/// cookies in accounts.json are only a guarded mirror for backup export.
///
/// Why this replaced the old design: every web view used to get
/// WKWebsiteDataStore.nonPersistent(), so the login existed only in memory
/// and in accounts.json, and accounts.json was rewritten from whatever
/// getAllCookies happened to return on switch/background — empty, partial,
/// or stale if the async read did not finish before suspension. One bad
/// read, or one server cookie rotation that never got saved, and the next
/// restore presented a dead session: "asked to log in again after a few
/// hours", while the same token imported fresh worked fine.
@MainActor
final class WebViewManager: ObservableObject {
    static let shared = WebViewManager()

    static let museURL = URL(string: "https://muse.ai")!
    static let desktopUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Safari/605.1.15"

    private var webViews: [UUID: WKWebView] = [:]
    /// Accounts whose store check / seeding has finished. Cookies are never
    /// read back into the mirror before this, so a half-seeded store can
    /// never be saved over a good mirror.
    private var readyAccountIDs: Set<UUID> = []
    private var saveTasks: [UUID: Task<Void, Never>] = [:]
    private let navigationHandler = WebViewNavigationHandler()
    private weak var accountStore: AccountStore?

    private init() {}

    /// Called once by AccountStore.init, so page-load saves know where the
    /// mirror lives. Weak: the store owns the app's lifetime, not us.
    func attach(store: AccountStore) {
        accountStore = store
    }

    // MARK: - Web views

    /// Returns the account's web view, creating it on first use.
    ///
    /// First creation checks the account's persistent cookie store before
    /// loading anything:
    /// - store empty (account from before this update, or freshly imported
    ///   with a new UUID): seed it from the accounts.json cookies, wait for
    ///   every setCookie to finish, then load;
    /// - store already has cookies: they are live and possibly newer than
    ///   the mirror (server rotation), so none of them is overwritten. Only
    ///   cookies that are MISSING from the store are filled in from the
    ///   mirror — session-only cookies are not guaranteed to survive an
    ///   app relaunch even in a persistent store, and without this a session-cookie login
    ///   would be lost on the next launch while analytics cookies made the
    ///   store look "non-empty". Expired mirror cookies are never seeded.
    /// Either way the first load happens only after seeding completes.
    func webView(for account: MuseAccount) -> WKWebView {
        if let existing = webViews[account.id] {
            return existing
        }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore(forIdentifier: account.id)
        // Ask for the desktop site, not the mobile one.
        config.defaultWebpagePreferences.preferredContentMode = .desktop
        config.allowsInlineMediaPlayback = true
        config.userContentController.addUserScript(WKUserScript(
            source: QuotaService.userScriptSource,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        ))

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = Self.desktopUserAgent
        webView.navigationDelegate = navigationHandler
        webView.uiDelegate = navigationHandler
        webViews[account.id] = webView

        prepareCookies(for: account, in: webView)
        return webView
    }

    /// The account's web view if one is already alive; never creates one.
    func existingWebView(for accountID: UUID) -> WKWebView? {
        webViews[accountID]
    }

    /// Accounts that currently have a live web view.
    var liveAccountIDs: [UUID] {
        Array(webViews.keys)
    }

    /// Drops the account's web view from memory. The persistent data store
    /// (the login) is deliberately left alone, so this is safe for memory
    /// pressure as well as for deletion; purgeAccountData(for:) is the one
    /// that wipes the login, and AccountStore.removeAccount calls it.
    func discardWebView(for accountID: UUID) {
        saveTasks[accountID]?.cancel()
        saveTasks.removeValue(forKey: accountID)
        // Leave the registry first: every async callback (cookie seeding,
        // navigation finished, the delayed quota retry, a cookie save
        // already in flight) checks identity against it and turns into a
        // no-op from here on.
        let webView = webViews.removeValue(forKey: accountID)
        readyAccountIDs.remove(accountID)
        guard let webView = webView else { return }
        webView.stopLoading()
        // Unload the page, not just stop it. Something else may still
        // retain this web view for a while (ContentView keeps the last
        // opened one so reopening is instant, a quota read in flight
        // captures it), and a merely-stopped muse.ai page keeps its JS,
        // timers and session alive in memory — able to write cookies or
        // local storage back into a data store that purgeAccountData is
        // about to wipe, and to answer quota reads for a deleted account.
        // about:blank tears the page down; its navigation-finished
        // callback finds no registry entry and does nothing.
        if let blank = URL(string: "about:blank") {
            webView.load(URLRequest(url: blank))
        }
    }

    /// Deletes everything the account left on disk: cookies, local storage,
    /// caches. Called by AccountStore.removeAccount.
    ///
    /// Uses removeData(ofTypes:modifiedSince:) rather than the iOS 17
    /// WKWebsiteDataStore.remove(forIdentifier:) — removeData's signature is
    /// long-standing and certain, and this code is written where it cannot
    /// be compiled. The empty store directory for that UUID stays behind;
    /// account UUIDs are never reused, so nothing can inherit it.
    func purgeAccountData(for accountID: UUID) {
        discardWebView(for: accountID)
        let store = WKWebsiteDataStore(forIdentifier: accountID)
        store.removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            modifiedSince: .distantPast
        ) {}
    }

    // MARK: - Seeding

    private func prepareCookies(for account: MuseAccount, in webView: WKWebView) {
        let cookieStore = webView.configuration.websiteDataStore.httpCookieStore
        cookieStore.getAllCookies { liveCookies in
            Task { @MainActor in
                // Deleted or discarded while we were looking: do nothing,
                // and in particular do not resurrect a purged store.
                guard self.webViews[account.id] === webView else { return }

                let liveKeys = Set(liveCookies.map {
                    Self.cookieKey(domain: $0.domain, path: $0.path, name: $0.name)
                })
                let now = Date().timeIntervalSince1970
                let missing = account.cookies.filter { stored in
                    if let expires = stored.expiresDate, stored.session != true, expires <= now {
                        return false
                    }
                    let key = Self.cookieKey(domain: stored.domain, path: stored.path, name: stored.name)
                    return !liveKeys.contains(key)
                }

                let group = DispatchGroup()
                for stored in missing {
                    guard let cookie = CookieSync.httpCookie(from: stored) else { continue }
                    group.enter()
                    cookieStore.setCookie(cookie) {
                        group.leave()
                    }
                }
                group.notify(queue: .main) {
                    Task { @MainActor in
                        guard self.webViews[account.id] === webView else { return }
                        self.readyAccountIDs.insert(account.id)
                        webView.load(URLRequest(url: Self.museURL))
                    }
                }
            }
        }
    }

    /// Identity of a cookie for the "is it already live?" check, normalised
    /// so a mirror entry cannot slip past and overwrite a live cookie: a
    /// __Host- cookie imported as ".muse.ai" lives in WebKit as
    /// "muse.ai" with Path=/, and the two must count as the same cookie.
    private static func cookieKey(domain: String, path: String, name: String) -> String {
        let host = String(domain.lowercased().drop(while: { $0 == "." }))
        let effectivePath = name.hasPrefix("__Host-") ? "/" : (path.isEmpty ? "/" : path)
        return "\(host)|\(effectivePath)|\(name)"
    }

    // MARK: - Cookie mirror

    /// Reads the live cookies out of an account's web view into the mirror.
    /// No-op until that account's seeding has finished; the value guards
    /// (never empty-over-good, never lose every auth cookie) live in
    /// AccountStore.updateCookies.
    func saveCookies(for accountID: UUID, into store: AccountStore) {
        saveCookies(for: accountID, into: store, completion: {})
    }

    private func saveCookies(for accountID: UUID, into store: AccountStore, completion: @escaping () -> Void) {
        guard readyAccountIDs.contains(accountID), let webView = webViews[accountID] else {
            completion()
            return
        }
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
            Task { @MainActor in
                // Deleted or discarded while the read was in flight: drop
                // the result instead of mirroring it. AccountStore
                // .updateCookies already refuses unknown accounts, so
                // this is the second lock on the same door — a save that
                // started before a delete can never write the account
                // back into accounts.json.
                guard self.webViews[accountID] === webView else {
                    completion()
                    return
                }
                // Sorted, because getAllCookies order is not stable and an
                // unsorted mirror would look "changed" on every page load.
                let stored = cookies.map(CookieSync.storedCookie(from:)).sorted {
                    ($0.domain, $0.path, $0.name) < ($1.domain, $1.path, $1.name)
                }
                store.updateCookies(id: accountID, cookies: stored)
                completion()
            }
        }
    }

    /// Saves cookies for every account that has a live web view, under a
    /// background task so the async cookie reads actually finish when this
    /// is called from scenePhase .background instead of being cut off by
    /// suspension.
    func saveAllCookies(into store: AccountStore) {
        let accountIDs = Array(webViews.keys)
        guard !accountIDs.isEmpty else { return }

        var taskID = UIBackgroundTaskIdentifier.invalid
        taskID = UIApplication.shared.beginBackgroundTask(withName: "Save Muse cookies") {
            if taskID != .invalid {
                UIApplication.shared.endBackgroundTask(taskID)
                taskID = .invalid
            }
        }
        let group = DispatchGroup()
        for accountID in accountIDs {
            group.enter()
            saveCookies(for: accountID, into: store) {
                group.leave()
            }
        }
        group.notify(queue: .main) {
            if taskID != .invalid {
                UIApplication.shared.endBackgroundTask(taskID)
                taskID = .invalid
            }
        }
    }

    /// Debounced mirror save after page loads: a navigation that rotates
    /// the session cookie is mirrored ~2 seconds later, and a burst of
    /// navigations collapses into one read.
    private func scheduleCookieSave(for accountID: UUID) {
        saveTasks[accountID]?.cancel()
        saveTasks[accountID] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled, let self = self, let store = self.accountStore else { return }
            self.saveTasks[accountID] = nil
            self.saveCookies(for: accountID, into: store)
        }
    }

    // MARK: - Navigation

    /// Called by WebViewNavigationHandler on every finished navigation.
    /// The account is found by web view identity, so there is no second
    /// registry to keep in sync and no reference cycle.
    func navigationDidFinish(_ webView: WKWebView) {
        guard let accountID = webViews.first(where: { $0.value === webView })?.key else { return }
        scheduleCookieSave(for: accountID)
        QuotaService.shared.refresh(accountID: accountID, webView: webView)
        // The page runtime can still be warming up at didFinish, so the first
        // quota read may find nothing. A failed read does not arm the
        // throttle, so one delayed retry is cheap; if the first read
        // succeeded, the throttle turns this into a no-op.
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard let self = self, self.webViews[accountID] === webView else { return }
            QuotaService.shared.refresh(accountID: accountID, webView: webView)
        }
    }
}

/// Sends links outside muse.ai to Safari instead of navigating inside the app,
/// and opens target=_blank links in the same web view (muse.ai) or Safari.
final class WebViewNavigationHandler: NSObject, WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            WebViewManager.shared.navigationDidFinish(webView)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        if url.scheme == "about" || url.host == "muse.ai" || url.host?.hasSuffix(".muse.ai") == true {
            decisionHandler(.allow)
            return
        }
        if url.scheme == "http" || url.scheme == "https" {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let url = navigationAction.request.url else { return nil }
        if url.host == "muse.ai" || url.host?.hasSuffix(".muse.ai") == true {
            webView.load(URLRequest(url: url))
        } else if url.scheme == "http" || url.scheme == "https" {
            UIApplication.shared.open(url)
        }
        return nil
    }
}
