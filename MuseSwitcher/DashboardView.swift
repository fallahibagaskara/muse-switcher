import SwiftUI
import UniformTypeIdentifiers

/// Home screen: account cards plus plain-cookie backup export/import.
/// The backup format is the same as the Mac app's, so accounts move
/// between the Mac and iPhone apps.
struct DashboardView: View {
    @EnvironmentObject private var store: AccountStore
    @State private var showImporter = false
    @State private var showShare = false
    @State private var exportURL: URL?
    @State private var alertMessage: String?
    @State private var showAlert = false

    var body: some View {
        List {
            Section("Accounts") {
                if store.accounts.isEmpty {
                    Text("No accounts yet. Add one from the sidebar to get started.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.accounts) { account in
                    Button {
                        store.selectAccount(id: account.id)
                    } label: {
                        HStack(spacing: 12) {
                            Circle()
                                .fill(Color(hex: account.colorHex))
                                .frame(width: 12, height: 12)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(account.name)
                                    .foregroundStyle(.primary)
                                Text(account.email ?? (account.isLoggedIn ? "Logged in" : "Not logged in"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text("\(account.cookieCount) cookies" + lastOpenedText(account))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }

            Section {
                Button {
                    exportBackup()
                } label: {
                    Label("Export all cookies", systemImage: "square.and.arrow.up")
                }
                Button {
                    showImporter = true
                } label: {
                    Label("Import backup", systemImage: "square.and.arrow.down")
                }
            } header: {
                Text("Plain cookies backup (JSON)")
            } footer: {
                Text("The backup file is unprotected — treat it like a password. It uses the same format as the Mac app, so you can move accounts between devices.")
            }
        }
        .navigationTitle("Dashboard")
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
            importBackup(result: result)
        }
        .sheet(isPresented: $showShare) {
            if let url = exportURL {
                ShareSheet(items: [url])
            }
        }
        .alert("Import backup", isPresented: $showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private func lastOpenedText(_ account: MuseAccount) -> String {
        guard let date = account.lastOpenedAt else { return "" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return " · last opened " + formatter.localizedString(for: date, relativeTo: Date())
    }

    private func exportBackup() {
        guard let data = CookieSync.exportData(accounts: store.accounts) else { return }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let fileName = "muse-switcher-cookies-\(formatter.string(from: Date())).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: url)
            exportURL = url
            showShare = true
        } catch {
            alertMessage = "Could not write the backup file."
            showAlert = true
        }
    }

    private func importBackup(result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            guard url.startAccessingSecurityScopedResource() else {
                alertMessage = "Could not access the selected file."
                showAlert = true
                return
            }
            defer { url.stopAccessingSecurityScopedResource() }
            guard let data = try? Data(contentsOf: url) else {
                alertMessage = "Could not read the selected file."
                showAlert = true
                return
            }
            let imported = CookieSync.importData(data, existing: store.accounts)
            guard !imported.added.isEmpty || imported.skipped > 0 else {
                alertMessage = "This file does not look like a Muse Switcher backup."
                showAlert = true
                return
            }
            for account in imported.added {
                store.addAccount(name: account.name, email: account.email, cookies: account.cookies)
            }
            let totalCookies = imported.added.reduce(0) { $0 + $1.cookieCount }
            alertMessage = "Imported \(imported.added.count) account(s) with \(totalCookies) cookies, skipped \(imported.skipped) duplicate(s)."
            showAlert = true
        case .failure:
            alertMessage = "Could not read the selected file."
            showAlert = true
        }
    }
}
