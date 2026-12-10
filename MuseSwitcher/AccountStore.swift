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
        accounts.removeAll { $0.id == id }
        if selection == .account(id) {
            selection = .dashboard
        }
        save()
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

    func updateCookies(id: UUID, cookies: [StoredCookie]) {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        // Only write when something actually changed, to avoid disk churn.
        if accounts[index].cookies != cookies {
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
