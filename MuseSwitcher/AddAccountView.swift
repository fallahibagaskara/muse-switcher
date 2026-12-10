import SwiftUI
import UniformTypeIdentifiers

/// Adds an account two ways: log in inside the app, or paste/import cookies.
struct AddAccountView: View {
    @EnvironmentObject private var store: AccountStore
    @Environment(\.dismiss) private var dismiss

    @State private var mode = 0 // 0 = login in app, 1 = import cookies
    @State private var name = ""
    @State private var email = ""
    @State private var importText = ""
    @State private var showImporter = false
    @State private var errorMessage: String?
    @State private var showError = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Method", selection: $mode) {
                        Text("Login in app").tag(0)
                        Text("Import cookies").tag(1)
                    }
                    .pickerStyle(.segmented)
                }

                Section("Account") {
                    TextField("Name", text: $name)
                    TextField("Email (optional)", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                }

                if mode == 0 {
                    Section {
                        Text("After creating the account, muse.ai opens in its own isolated view. Sign in once — your session is saved automatically.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Button("Create account") {
                        createLoginAccount()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                } else {
                    Section("Paste cookies") {
                        TextEditor(text: $importText)
                            .frame(minHeight: 140)
                            .font(.system(.body, design: .monospaced))
                        Text("Accepts a JSON array, Netscape cookies.txt, or a raw name=value; header. Get them from the Cookie Editor browser extension on your Mac.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button("Import cookies") {
                        importPastedCookies()
                    }
                    .disabled(importText.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("Choose a file…") {
                        showImporter = true
                    }
                }
            }
            .navigationTitle("Add account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
                importFile(result: result)
            }
            .alert("Could not import", isPresented: $showError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func accountName() -> String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "Account \(store.accounts.count + 1)" : trimmed
    }

    private func createLoginAccount() {
        let account = store.addAccount(name: accountName(), email: email.isEmpty ? nil : email)
        store.selectAccount(id: account.id)
        dismiss()
    }

    private func importPastedCookies() {
        let cookies = CookieSync.parseCookieInput(importText)
        guard !cookies.isEmpty else {
            errorMessage = "No cookies found. Paste a JSON array, Netscape cookies.txt, or a raw Cookie header."
            showError = true
            return
        }
        let account = store.addAccount(name: accountName(), email: email.isEmpty ? nil : email, cookies: cookies)
        store.selectAccount(id: account.id)
        dismiss()
    }

    private func importFile(result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            guard url.startAccessingSecurityScopedResource() else {
                errorMessage = "Could not access the selected file."
                showError = true
                return
            }
            defer { url.stopAccessingSecurityScopedResource() }
            guard let data = try? Data(contentsOf: url) else {
                errorMessage = "Could not read the selected file."
                showError = true
                return
            }
            // A full backup first, otherwise treat the file as cookie text.
            let backup = CookieSync.importData(data, existing: store.accounts)
            if !backup.added.isEmpty || backup.skipped > 0 {
                for account in backup.added {
                    let added = store.addAccount(name: account.name, email: account.email, cookies: account.cookies)
                    store.selectAccount(id: added.id)
                }
                dismiss()
                return
            }
            if let text = String(data: data, encoding: .utf8) {
                let cookies = CookieSync.parseCookieInput(text)
                if !cookies.isEmpty {
                    let account = store.addAccount(name: accountName(), email: email.isEmpty ? nil : email, cookies: cookies)
                    store.selectAccount(id: account.id)
                    dismiss()
                    return
                }
            }
            errorMessage = "No cookies found in this file."
            showError = true
        case .failure:
            errorMessage = "Could not read the selected file."
            showError = true
        }
    }
}
