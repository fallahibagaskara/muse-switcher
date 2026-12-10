import Foundation
import UIKit
import WebKit

/// Owns one WKWebView per account. Each web view has its own non-persistent
/// data store (isolated cookie jar) and a desktop user agent, so muse.ai
/// serves the real desktop UI — Spaces, Library, everything — just like
/// the Mac app. Cookies are saved to the AccountStore on backgrounding
/// and on account switch, and restored before the first load.
@MainActor
final class WebViewManager: ObservableObject {
    static let shared = WebViewManager()

    static let museURL = URL(string: "https://muse.ai")!
    static let desktopUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Safari/605.1.15"

    private var webViews: [UUID: WKWebView] = [:]
    private var loadedAccountIDs: Set<UUID> = []
    private let navigationHandler = WebViewNavigationHandler()

    private init() {}

    /// Returns the account's web view, creating it on first use.
    /// Saved cookies are restored into the fresh data store before muse.ai loads.
    func webView(for account: MuseAccount) -> WKWebView {
        if let existing = webViews[account.id] {
            return existing
        }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore.nonPersistent()
        // Ask for the desktop site, not the mobile one.
        config.defaultWebpagePreferences.preferredContentMode = .desktop
        config.allowsInlineMediaPlayback = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = Self.desktopUserAgent
        webView.navigationDelegate = navigationHandler
        webView.uiDelegate = navigationHandler
        webViews[account.id] = webView

        restoreCookies(account.cookies, into: webView) { [weak self] in
            guard let self = self else { return }
            if !self.loadedAccountIDs.contains(account.id) {
                self.loadedAccountIDs.insert(account.id)
                webView.load(URLRequest(url: Self.museURL))
            }
        }
        return webView
    }

    /// Drops a deleted account's web view and its in-memory cookies.
    func discardWebView(for accountID: UUID) {
        webViews[accountID]?.stopLoading()
        webViews.removeValue(forKey: accountID)
        loadedAccountIDs.remove(accountID)
    }

    // MARK: - Cookie save / restore

    private func restoreCookies(_ cookies: [StoredCookie], into webView: WKWebView, completion: @escaping () -> Void) {
        let store = webView.configuration.websiteDataStore.httpCookieStore
        let group = DispatchGroup()
        for stored in cookies {
            guard let cookie = CookieSync.httpCookie(from: stored) else { continue }
            group.enter()
            store.setCookie(cookie) {
                group.leave()
            }
        }
        group.notify(queue: .main, execute: completion)
    }

    /// Reads the live cookies out of an account's web view into the store.
    func saveCookies(for accountID: UUID, into store: AccountStore) {
        guard let webView = webViews[accountID] else { return }
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
            Task { @MainActor in
                store.updateCookies(id: accountID, cookies: cookies.map(CookieSync.storedCookie(from:)))
            }
        }
    }

    /// Saves cookies for every account that has a live web view.
    func saveAllCookies(into store: AccountStore) {
        for accountID in webViews.keys {
            saveCookies(for: accountID, into: store)
        }
    }
}

/// Sends links outside muse.ai to Safari instead of navigating inside the app,
/// and opens target=_blank links in the same web view (muse.ai) or Safari.
final class WebViewNavigationHandler: NSObject, WKNavigationDelegate, WKUIDelegate {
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
