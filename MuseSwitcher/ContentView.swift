import SwiftUI
import WebKit

struct ContentView: View {
    @EnvironmentObject private var store: AccountStore
    @State private var showAddAccount = false
    @State private var currentWebView: WKWebView?
    @State private var currentAccountID: UUID?

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detailView
        }
        .onAppear {
            switchTo(store.selection)
        }
        .onChange(of: store.selection) { _, newSelection in
            switchTo(newSelection)
        }
        .sheet(isPresented: $showAddAccount) {
            AddAccountView()
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List(selection: $store.selection) {
            Section {
                Label("Dashboard", systemImage: "square.grid.2x2")
                    .tag(SidebarSelection.dashboard)
            }
            Section("Accounts") {
                ForEach(store.accounts) { account in
                    Label {
                        VStack(alignment: .leading) {
                            Text(account.name)
                            Text(account.email ?? (account.isLoggedIn ? "Logged in" : "Not logged in"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Circle()
                            .fill(Color(hex: account.colorHex))
                            .frame(width: 12, height: 12)
                    }
                    .tag(SidebarSelection.account(account.id))
                }
                .onDelete(perform: deleteAccounts)
                .onMove(perform: store.moveAccounts)
            }
        }
        .navigationTitle("Muse Switcher")
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                EditButton()
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showAddAccount = true
                } label: {
                    Label("Add account", systemImage: "plus")
                }
            }
        }
    }

    // MARK: - Detail

    @ViewBuilder
    private var detailView: some View {
        if let webView = currentWebView,
           case let .account(id) = store.selection,
           let account = store.account(id: id) {
            MuseWebView(webView: webView)
                .navigationTitle(account.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            webView.reload()
                        } label: {
                            Label("Reload", systemImage: "arrow.clockwise")
                        }
                    }
                }
        } else {
            DashboardView()
        }
    }

    // MARK: - Switching

    private func switchTo(_ selection: SidebarSelection?) {
        guard case let .account(id) = selection,
              let account = store.account(id: id) else {
            if let previous = currentAccountID {
                WebViewManager.shared.saveCookies(for: previous, into: store)
            }
            currentAccountID = nil
            currentWebView = nil
            return
        }
        if let previous = currentAccountID, previous != id {
            WebViewManager.shared.saveCookies(for: previous, into: store)
        }
        currentAccountID = id
        currentWebView = WebViewManager.shared.webView(for: account)
        store.recordOpened(id: id)
    }

    private func deleteAccounts(at offsets: IndexSet) {
        for index in offsets {
            let account = store.accounts[index]
            WebViewManager.shared.discardWebView(for: account.id)
            store.removeAccount(id: account.id)
        }
    }
}

extension Color {
    /// Hex like "#3B82F6" or "3B82F6".
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let red = Double((int >> 16) & 0xFF) / 255
        let green = Double((int >> 8) & 0xFF) / 255
        let blue = Double(int & 0xFF) / 255
        self.init(red: red, green: green, blue: blue)
    }
}
