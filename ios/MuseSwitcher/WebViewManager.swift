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
    /// The login popup currently on screen, if any, and the account web
    /// view that opened it (always the account's own web view, never
    /// another popup — presentPopup resolves the chain). Published so
    /// ContentView can overlay it full screen. A popup exists only while
    /// it is visible: closing it clears this same state, so a login can
    /// never disappear into a hidden window.
    @Published private(set) var popupWebView: WKWebView?
    @Published private(set) var popupHost: String?
    private var popupOpener: WKWebView?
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
        // A login popup opened by this account dies with it: its store
        // is the account's store, and a popup without an account behind
        // it would be a window onto a login that no longer belongs to
        // anyone.
        if let webView, popupOpener === webView, let popup = popupWebView {
            dismissPopup(popup)
        }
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

    // MARK: - Login popup

    /// Shows a login popup (Meta / Google / Apple sign-in) opened by an
    /// account's web view. The popup itself was already built from the
    /// opener's data store by WebViewNavigationHandler; this only puts it
    /// on screen. One popup at a time: a login flow never needs two, and
    /// a stale one is closed rather than stacked invisibly behind the
    /// new one. A popup whose opener is itself a popup (a second
    /// window.open from inside the login page) is re-rooted to the
    /// account's own web view, so closing it reloads the account, not
    /// the other popup.
    func presentPopup(_ popup: WKWebView, opener: WKWebView) {
        let rootOpener = (popupWebView === opener ? popupOpener : nil) ?? opener
        if let old = popupWebView, old !== popup {
            dismissPopup(old)
        }
        popupOpener = rootOpener
        popupHost = popup.url?.host
        popupWebView = popup
    }

    /// Closes the login popup. With reloadOpener the account's own web
    /// view reloads — used when the popup landed back on muse.ai, which
    /// means the login finished in the shared store, so the account now
    /// comes up logged in. The mirror is saved right away too, so the
    /// fresh session is on disk even if the app is backgrounded before
    /// the reload's debounced save runs.
    func dismissPopup(_ popup: WKWebView, reloadOpener: Bool = false) {
        guard popupWebView === popup else { return }
        navigationHandler.forgetPopup(popup)
        popup.stopLoading()
        popupWebView = nil
        popupHost = nil
        let opener = popupOpener
        popupOpener = nil
        if reloadOpener, let opener, webViews.values.contains(where: { $0 === opener }) {
            opener.reload()
            if let accountID = webViews.first(where: { $0.value === opener })?.key,
               let store = accountStore {
                saveCookies(for: accountID, into: store)
            }
        }
    }

    // MARK: - Navigation

    /// Called by WebViewNavigationHandler on every finished navigation.
    /// The account is found by web view identity, so there is no second
    /// registry to keep in sync and no reference cycle.
    func navigationDidFinish(_ webView: WKWebView) {
        if webView === popupWebView {
            // Login popup only: show its host in the popup title so the
            // user can see they are on accounts.google.com / Meta, not a
            // spoofed page. No quota read, no cookie save — the popup is
            // not an account web view, and its store is the opener's.
            popupHost = webView.url?.host
            return
        }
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

/// Navigation policy for an account's web view (and its login popup).
///
/// Only the login flow leaves muse.ai, and only to the auth hosts the
/// macOS desktop app allows (AppController.createWebViewWith): the login
/// itself runs through Meta / Google / Apple, so those pages must load
/// inside the app, in the account's own cookie store — thrown out to
/// Safari, the login would complete in Safari's jar and the app would
/// still be logged out. Any other link still goes to Safari, as before.
final class WebViewNavigationHandler: NSObject, WKNavigationDelegate, WKUIDelegate {
    /// Popups currently alive, tracked by identity. WKUIDelegate calls
    /// land on the main thread, so no actor hop is needed to consult
    /// this; WebViewManager owns the matching presentation state.
    private var popups = NSHashTable<WKWebView>.weakObjects()

    /// Hosts that may navigate inside the app, copied verbatim from the
    /// desktop allowlist — exact-or-subdomain for muse.ai / meta.com /
    /// facebook.com, `contains` for google.com / apple.com. Not widened:
    /// anything else still goes to Safari.
    static func isAllowedInAppHost(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        return host == "muse.ai" || host.hasSuffix(".muse.ai")
            || host == "meta.com" || host.hasSuffix(".meta.com")
            || host == "facebook.com" || host.hasSuffix(".facebook.com")
            || host.contains("google.com") || host.contains("apple.com")
    }

    /// Whether this web view is a login popup (as opposed to an
    /// account's own web view). Called from decidePolicyFor, which must
    /// answer synchronously, so this is a plain identity check here —
    /// the manager holds the same popup behind @MainActor.
    func isPopup(_ webView: WKWebView) -> Bool {
        popups.contains(webView)
    }

    /// Forgets a popup that the manager has closed, so a web view created
    /// later at the same address is never mistaken for one.
    func forgetPopup(_ webView: WKWebView) {
        popups.remove(webView)
    }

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
        if url.scheme == "about" || Self.isAllowedInAppHost(url.host) {
            if isPopup(webView),
               url.host == "muse.ai" || url.host?.hasSuffix(".muse.ai") == true {
                // The popup landed back on muse.ai: the login finished in
                // the shared store. Close the popup and reload the
                // account's own web view so it comes up logged in, instead
                // of leaving the user staring at muse.ai inside a popup
                // while the account behind it still looks logged out.
                Task { @MainActor in
                    WebViewManager.shared.dismissPopup(webView, reloadOpener: true)
                }
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
            return
        }
        if url.scheme == "http" || url.scheme == "https" {
            if isPopup(webView) {
                // The popup wandered off to a non-auth site: close it
                // rather than stranding a blank window, then open the
                // link outside like any other external link.
                Task { @MainActor in
                    WebViewManager.shared.dismissPopup(webView)
                }
            }
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let url = navigationAction.request.url else {
            // window.open() with no URL yet: the real destination arrives
            // next — the login flow opens a blank window and then
            // navigates it to the auth host. Desktop allows these too;
            // without a popup the login has nowhere to go.
            return makePopup(from: webView, configuration: configuration)
        }
        if url.absoluteString == "about:blank" {
            return makePopup(from: webView, configuration: configuration)
        }
        if url.host == "muse.ai" || url.host?.hasSuffix(".muse.ai") == true {
            // A muse.ai link that asked for a new window still opens in
            // the account's own web view, as before — no separate window
            // is needed for the app itself.
            webView.load(URLRequest(url: url))
            return nil
        }
        if Self.isAllowedInAppHost(url.host) {
            return makePopup(from: webView, configuration: configuration)
        }
        if url.scheme == "http" || url.scheme == "https" {
            UIApplication.shared.open(url)
        }
        return nil
    }

    /// Builds the in-app popup for an allowed auth host.
    ///
    /// The data store is the whole point, and it is pinned explicitly:
    /// WebKit hands us a configuration cloned from the opener, but that
    /// is an implementation detail this code does not rely on — the
    /// opener's store is assigned outright, so the popup can never fall
    /// back to the shared default store and log the user into the wrong
    /// jar. The opener is always an account web view built by
    /// WebViewManager.webView(for:) with
    /// WKWebsiteDataStore(forIdentifier: account.id), or a popup built
    /// the same way, so the chain is rooted in the account's own
    /// persistent store; no WKWebViewConfiguration() of ours is ever
    /// created on this path (the file's only other one is webView(for:)).
    /// The popup inherits the opener's desktop user agent and delegates,
    /// and WebViewManager presents it full screen from ContentView — it
    /// exists only while it is visible.
    private func makePopup(from opener: WKWebView, configuration: WKWebViewConfiguration) -> WKWebView {
        configuration.websiteDataStore = opener.configuration.websiteDataStore
        configuration.defaultWebpagePreferences.preferredContentMode = .desktop
        let popup = WKWebView(frame: .zero, configuration: configuration)
        popup.customUserAgent = opener.customUserAgent
        popup.navigationDelegate = self
        popup.uiDelegate = self
        popups.add(popup)
        Task { @MainActor in
            WebViewManager.shared.presentPopup(popup, opener: opener)
        }
        return popup
    }

    func webViewDidClose(_ webView: WKWebView) {
        // window.close() from inside the popup (the auth page closing
        // itself, or the opener closing it): drop it. No reload — a
        // finished login already closed it via the muse.ai redirect, and
        // a login the user abandoned needs no reload.
        guard popups.contains(webView) else { return }
        popups.remove(webView)
        Task { @MainActor in
            WebViewManager.shared.dismissPopup(webView)
        }
    }
}
