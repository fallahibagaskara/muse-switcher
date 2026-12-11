import Foundation

/// The source of truth for accounts. Persists to accounts.json in
/// Application Support on every change.
@MainActor
final class AccountStore: ObservableObject {
    @Published var accounts: [MuseAccount] = []
    @Published var selection: SidebarSelection? = .dashboard

    private let fileURL: URL
    private let selectionKey = "muse-switcher-selected-account"

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        self.fileURL = support.appendingPathComponent("accounts.json")
        load()
        if let raw = UserDefaults.standard.string(forKey: selectionKey),
           let uuid = UUID(uuidString: raw),
           accounts.contains(where: { $0.id == uuid }) {
            selection = .account(uuid)
        }
        // Lets WebViewManager mirror cookies after each page load without
        // every view having to hand it the store.
        WebViewManager.shared.attach(store: self)
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        guard let decoded = try? JSONDecoder().decode([MuseAccount].self, from: data) else { return }
        accounts = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(accounts) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    // MARK: - CRUD

    @discardableResult
    func addAccount(name: String, email: String? = nil, cookies: [StoredCookie] = []) -> MuseAccount {
        let color = accountPalette[accounts.count % accountPalette.count]
        let account = MuseAccount(name: name, email: email, colorHex: color, cookies: cookies)
        accounts.append(account)
        save()
        return account
    }

    func removeAccount(id: UUID) {
        removeAccounts(ids: [id])
    }

    /// Deletes several accounts in one pass — the only delete path, so a
    /// single delete and Manage accounts' Select mode can never drift.
    /// IDs that no longer exist are ignored.
    ///
    /// The order matters, even though everything here is synchronous on
    /// the main actor (so no async completion can interleave with it):
    ///
    /// 1. If the open account is going away, selection returns to the
    ///    dashboard first — through selectDashboard(), so the persisted
    ///    selection key is cleared too, not left pointing at a dead UUID.
    /// 2. The rows leave `accounts` and accounts.json is written once.
    ///    From here on a cookie save that was already in flight cannot
    ///    write anything back: updateCookies (and recordOpened) guard on
    ///    the account still existing.
    /// 3. Each account's live web view is discarded and its persistent
    ///    website data store purged — otherwise the login outlives the
    ///    account. Discarding also cancels any debounced cookie save.
    /// 4. Quota snapshots / refreshing state are forgotten and the disk
    ///    cache rewritten once; QuotaService tombstones the IDs, so a
    ///    quota read still in flight in a discarded web view cannot
    ///    publish (and re-cache) a snapshot for a deleted account.
    ///
    /// Account UUIDs are never reused, so nothing can inherit what a
    /// deleted account left behind.
    func removeAccounts(ids: Set<UUID>) {
        let existing = Set(accounts.map { $0.id })
        let doomed = ids.intersection(existing)
        guard !doomed.isEmpty else { return }

        if case let .account(selectedID) = selection, doomed.contains(selectedID) {
            selectDashboard()
        }
        accounts.removeAll { doomed.contains($0.id) }
        save()
        for id in doomed {
            WebViewManager.shared.purgeAccountData(for: id)
        }
        QuotaService.shared.forget(accountIDs: doomed)
    }

    func renameAccount(id: UUID, newName: String) {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        accounts[index].name = newName
        save()
    }

    func moveAccounts(fromOffsets: IndexSet, toOffset: Int) {
        accounts.move(fromOffsets: fromOffsets, toOffset: toOffset)
        save()
    }

    /// Updates the cookie mirror used for backup export.
    ///
    /// Guarded: the live persistent data store is the source of truth, and
    /// a read from it can legitimately come back empty or partial (web view
    /// still seeding, WebKit process restarted, page mid-redirect). Writing
    /// that over a good mirror is how a working login used to be lost, so:
    /// 1. a non-empty mirror is never replaced by an empty set;
    /// 2. if the mirror holds an auth cookie (non-empty value, name matched
    ///    by CookieSync.isAuthCookieName) and the new set holds none at all,
    ///    the new set is refused.
    /// A set that still has some auth cookie is accepted, so normal server
    /// cookie rotation keeps flowing into the mirror. Side effect, accepted
    /// on purpose: logging out inside the web page does not clear the mirror
    /// (delete the account for that).
    func updateCookies(id: UUID, cookies: [StoredCookie]) {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        let existing = accounts[index].cookies
        if cookies.isEmpty && !existing.isEmpty { return }
        let hasAuth = { (set: [StoredCookie]) in
            set.contains { !$0.value.isEmpty && CookieSync.isAuthCookieName($0.name) }
        }
        if hasAuth(existing) && !hasAuth(cookies) { return }
        // Only write when something actually changed, to avoid disk churn.
        if existing != cookies {
            accounts[index].cookies = cookies
            save()
        }
    }

    func recordOpened(id: UUID) {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        accounts[index].lastOpenedAt = Date()
        save()
    }

    func account(id: UUID) -> MuseAccount? {
        accounts.first { $0.id == id }
    }

    func selectAccount(id: UUID) {
        selection = .account(id)
        UserDefaults.standard.set(id.uuidString, forKey: selectionKey)
    }

    func selectDashboard() {
        selection = .dashboard
        UserDefaults.standard.removeObject(forKey: selectionKey)
    }
}
