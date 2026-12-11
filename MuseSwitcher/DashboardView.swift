import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

/// Home screen: a summary card, one card per account with its quota at a
/// glance, and plain-cookie backup export/import. The backup format is the
/// same as the Mac app's, so accounts move between the Mac and iPhone apps.
///
/// Quota is filled in automatically when an account is opened. This screen
/// never opens web views on its own: the refresh button (and pull to
/// refresh) only re-check accounts whose web view is already live, and an
/// account that was never checked simply says so.
struct DashboardView: View {
    let onAddAccount: () -> Void

    @EnvironmentObject private var store: AccountStore
    @ObservedObject private var quota = QuotaService.shared
    @State private var showImporter = false
    @State private var activeSheet: DashboardSheet?
    @State private var alertMessage: String?
    @State private var showAlert = false
    @State private var pendingDeletion: MuseAccount?
    @State private var showDeleteConfirmation = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if store.accounts.isEmpty {
                    emptyState
                } else {
                    summaryCard
                    accountsSection
                }
                backupSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Muse Switcher")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    onAddAccount()
                } label: {
                    Label("Add account", systemImage: "plus")
                }
            }
        }
        .refreshable {
            refreshLiveAccounts()
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
            importBackup(result: result)
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .manage:
                ManageAccountsView()
            case .rename(let account):
                RenameAccountView(account: account)
            case .share(let url):
                ShareSheet(items: [url])
            }
        }
        .alert("Import backup", isPresented: $showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
        .confirmationDialog("Delete account?", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
            if let account = pendingDeletion {
                Button("Delete \(account.name)", role: .destructive) {
                    deleteMuseAccount(account, from: store)
                    pendingDeletion = nil
                }
            }
            Button("Cancel", role: .cancel) {
                pendingDeletion = nil
            }
        } message: {
            Text("The account and its saved session cookies are removed from this iPhone. This cannot be undone.")
        }
    }

    // MARK: - Summary

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(accountCountText)
                        .font(.title2.weight(.bold))
                    Text(summarySubtitle)
                        .font(.subheadline)
                        .foregroundStyle(Color.white.opacity(0.85))
                }
                Spacer(minLength: 8)
                if !WebViewManager.shared.liveAccountIDs.isEmpty {
                    refreshButton
                }
            }

            Divider()
                .overlay(Color.white.opacity(0.25))

            if let best = bestQuota {
                HStack(spacing: 12) {
                    Image(systemName: "bolt.fill")
                        .font(.subheadline.weight(.bold))
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Color.white.opacity(0.2)))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Most quota left")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.white.opacity(0.85))
                        Text("\(best.account.name) — \(best.remaining)% left")
                            .font(.headline)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Button("Open") {
                        store.selectAccount(id: best.account.id)
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color.indigo)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color.white))
                    .buttonStyle(.plain)
                }
            } else {
                Label("Open an account and its quota will show up here.", systemImage: "gauge")
                    .font(.subheadline)
                    .foregroundStyle(Color.white.opacity(0.9))
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.heroGradient)
        .overlay(alignment: .topTrailing) {
            Circle()
                .fill(Color.white.opacity(0.12))
                .frame(width: 170, height: 170)
                .offset(x: 55, y: -75)
                .accessibilityHidden(true)
        }
        .overlay(alignment: .bottomTrailing) {
            Circle()
                .fill(Color.white.opacity(0.08))
                .frame(width: 110, height: 110)
                .offset(x: 30, y: 55)
                .accessibilityHidden(true)
        }
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous))
        .shadow(color: Color.indigo.opacity(0.3), radius: 12, x: 0, y: 6)
    }

    private var refreshButton: some View {
        Button {
            refreshLiveAccounts()
        } label: {
            HStack(spacing: 6) {
                if quota.refreshing.isEmpty {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption.weight(.bold))
                } else {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                }
                Text("Quota")
                    .font(.caption.weight(.bold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(Color.white.opacity(0.2)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!quota.refreshing.isEmpty)
        .accessibilityLabel("Refresh quota for open accounts")
    }

    private var accountCountText: String {
        store.accounts.count == 1 ? "1 account" : "\(store.accounts.count) accounts"
    }

    private var summarySubtitle: String {
        let loggedIn = store.accounts.filter { $0.isLoggedIn }.count
        let checked = store.accounts.filter { quota.snapshots[$0.id] != nil }.count
        return "\(loggedIn) logged in · \(checked) quota checked"
    }

    /// The account with the most plan quota left, among checked accounts
    /// whose page reported a percentage.
    private var bestQuota: (account: MuseAccount, remaining: Int)? {
        var best: (account: MuseAccount, remaining: Int)? = nil
        for account in store.accounts {
            guard let snapshot = quota.snapshots[account.id],
                  let remaining = snapshot.displayPlanRemainingPercent else { continue }
            if let current = best, remaining <= current.remaining { continue }
            best = (account: account, remaining: remaining)
        }
        return best
    }

    /// Re-checks quota only where a web view is already alive. Accounts
    /// that were never opened stay untouched — no surprise page loads,
    /// no memory spike from opening every account at once.
    private func refreshLiveAccounts() {
        for id in WebViewManager.shared.liveAccountIDs {
            if let webView = WebViewManager.shared.existingWebView(for: id) {
                QuotaService.shared.refresh(accountID: id, webView: webView, force: true)
            }
        }
    }

    // MARK: - Accounts

    private var accountsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("Accounts")
                    .font(.title3.weight(.bold))
                Text("\(store.accounts.count)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color(uiColor: .secondarySystemFill)))
                Spacer()
                Button("Manage") {
                    activeSheet = .manage
                }
                .font(.subheadline.weight(.semibold))
                .accessibilityLabel("Manage accounts: reorder, rename or delete")
            }

            ForEach(store.accounts) { account in
                accountCard(account)
            }
        }
    }

    private func accountCard(_ account: MuseAccount) -> some View {
        Button {
            store.selectAccount(id: account.id)
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    AccountAvatar(account: account)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.name)
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(account.email ?? (account.isLoggedIn ? "Logged in" : "Not logged in"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    if quota.refreshing.contains(account.id) {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }

                quotaSection(for: account)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .appCard()
            .contentShape(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens this account")
        .contextMenu {
            Button {
                store.selectAccount(id: account.id)
            } label: {
                Label("Open account", systemImage: "arrow.up.forward.app")
            }
            Button {
                activeSheet = .rename(account)
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            Button {
                activeSheet = .manage
            } label: {
                Label("Reorder accounts", systemImage: "arrow.up.arrow.down")
            }
            Divider()
            Button(role: .destructive) {
                pendingDeletion = account
                showDeleteConfirmation = true
            } label: {
                Label("Delete account", systemImage: "trash")
            }
        }
    }

    @ViewBuilder
    private func quotaSection(for account: MuseAccount) -> some View {
        if let snapshot = quota.snapshots[account.id] {
            VStack(alignment: .leading, spacing: 12) {
                QuotaMeter(
                    label: snapshot.planLabel,
                    value: snapshot.planValue,
                    subtext: snapshot.planSubtext,
                    remainingPercent: snapshot.displayPlanRemainingPercent
                )
                if snapshot.extraLabel != nil || snapshot.extraValue != nil {
                    QuotaMeter(
                        label: snapshot.extraLabel ?? "Additional tokens",
                        value: snapshot.extraValue ?? "",
                        subtext: snapshot.extraSubtext,
                        remainingPercent: snapshot.displayExtraRemainingPercent
                    )
                }
                Label("Checked \(AppTheme.relativeText(for: snapshot.checkedAt))", systemImage: "clock")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            HStack(spacing: 8) {
                Image(systemName: "gauge")
                    .foregroundStyle(.secondary)
                Text("Open to check quota" + lastOpenedText(account))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(uiColor: .tertiarySystemFill))
            )
        }
    }

    private func lastOpenedText(_ account: MuseAccount) -> String {
        guard let date = account.lastOpenedAt else { return "" }
        return " · last opened " + AppTheme.relativeText(for: date)
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "person.2.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 84, height: 84)
                .background(Circle().fill(AppTheme.heroGradient))
                .shadow(color: Color.indigo.opacity(0.35), radius: 12, x: 0, y: 6)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text("No accounts yet")
                    .font(.title2.weight(.bold))
                Text("Add your first Muse account and switch between accounts without logging in again. Each one keeps its own isolated session, with the real desktop muse.ai.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button {
                onAddAccount()
            } label: {
                Label("Add account", systemImage: "plus")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Button {
                showImporter = true
            } label: {
                Label("Import a backup instead", systemImage: "square.and.arrow.down")
                    .font(.subheadline.weight(.semibold))
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .appCard()
        .padding(.top, 24)
    }

    // MARK: - Backup

    private var backupSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Backup")
                .font(.title3.weight(.bold))

            VStack(spacing: 0) {
                backupRow(
                    title: "Export all cookies",
                    subtitle: "Plain cookies backup (JSON)",
                    systemImage: "square.and.arrow.up",
                    tint: .blue
                ) {
                    exportBackup()
                }
                Divider()
                    .padding(.leading, 68)
                backupRow(
                    title: "Import backup",
                    subtitle: "Same format as the Mac app",
                    systemImage: "square.and.arrow.down",
                    tint: .indigo
                ) {
                    showImporter = true
                }
            }
            .appCard()

            Label("The backup file is unprotected — treat it like a password. It uses the same format as the Mac app, so you can move accounts between devices.", systemImage: "lock.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
    }

    private func backupRow(title: String, subtitle: String, systemImage: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(tint))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func exportBackup() {
        guard let data = CookieSync.exportData(accounts: store.accounts) else { return }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let fileName = "muse-switcher-cookies-\(formatter.string(from: Date())).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: url)
            activeSheet = .share(url)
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

/// The one sheet the dashboard can show at a time. A single item-driven
/// sheet instead of three stacked `sheet` modifiers, which SwiftUI has
/// historically been flaky about.
private enum DashboardSheet: Identifiable {
    case manage
    case rename(MuseAccount)
    case share(URL)

    var id: String {
        switch self {
        case .manage:
            return "manage"
        case .rename(let account):
            return "rename-\(account.id.uuidString)"
        case .share(let url):
            return "share-\(url.path)"
        }
    }
}

/// Deletes an account. The store purges the account's web view and on-disk
/// session data as part of removal, so this is the single delete path shared
/// by the dashboard card menu and the manage page — the two can never drift.
@MainActor
func deleteMuseAccount(_ account: MuseAccount, from store: AccountStore) {
    store.removeAccount(id: account.id)
}

// MARK: - Manage accounts

/// Where reorder lives now that the dashboard is cards instead of a List:
/// a dedicated page with the native drag handles (Edit), plus rename and
/// delete with confirmation per account. Delete is deliberately NOT the
/// List's swipe-to-delete, so it always asks first.
struct ManageAccountsView: View {
    @EnvironmentObject private var store: AccountStore
    @Environment(\.dismiss) private var dismiss
    @State private var renameTarget: MuseAccount?
    @State private var pendingDeletion: MuseAccount?
    @State private var showDeleteConfirmation = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.accounts) { account in
                        accountRow(account)
                    }
                    .onMove(perform: store.moveAccounts)
                } header: {
                    Text("Accounts")
                } footer: {
                    Text("Tap Edit, then drag the handles to change the order accounts appear in on the dashboard and in the switcher.")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Manage accounts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    EditButton()
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $renameTarget) { account in
                RenameAccountView(account: account)
            }
            .confirmationDialog("Delete account?", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
                if let account = pendingDeletion {
                    Button("Delete \(account.name)", role: .destructive) {
                        deleteMuseAccount(account, from: store)
                        pendingDeletion = nil
                    }
                }
                Button("Cancel", role: .cancel) {
                    pendingDeletion = nil
                }
            } message: {
                Text("The account and its saved session cookies are removed from this iPhone. This cannot be undone.")
            }
        }
    }

    private func accountRow(_ account: MuseAccount) -> some View {
        HStack(spacing: 12) {
            AccountAvatar(account: account, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(account.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Text(account.email ?? (account.isLoggedIn ? "Logged in" : "Not logged in"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text("\(account.cookieCount) cookies")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Menu {
                Button {
                    renameTarget = account
                } label: {
                    Label("Rename", systemImage: "pencil")
                }
                Divider()
                Button(role: .destructive) {
                    pendingDeletion = account
                    showDeleteConfirmation = true
                } label: {
                    Label("Delete account", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel("Actions for \(account.name)")
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Rename

/// Small focused rename sheet, used from both the dashboard card menu and
/// the manage page. (The store always supported renaming; the old UI never
/// exposed it.)
struct RenameAccountView: View {
    let account: MuseAccount

    @EnvironmentObject private var store: AccountStore
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @FocusState private var nameIsFocused: Bool

    init(account: MuseAccount) {
        self.account = account
        _name = State(initialValue: account.name)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        AccountAvatar(account: account, size: 40)
                        TextField("Account name", text: $name)
                            .focused($nameIsFocused)
                            .submitLabel(.done)
                            .onSubmit { save() }
                    }
                } footer: {
                    Text("Only the name shown in this app changes. The Muse account itself is untouched.")
                }
            }
            .navigationTitle("Rename account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { nameIsFocused = true }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        store.renameAccount(id: account.id, newName: trimmed)
        dismiss()
    }
}
