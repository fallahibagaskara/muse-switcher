import SwiftUI
import UIKit
import WebKit

/// Group Chats screen: pick 2-4 accounts, one prompt, replies stacked as
/// cards with a live status each. Presented as a full-screen cover from the
/// dashboard; owns its NavigationStack and its close button.
///
/// The load-bearing layout detail is the ZStack: while a session runs, the
/// participants' WKWebViews stay mounted at the full size of the content
/// area, behind this screen's opaque background. That is the desktop trick
/// (unhidden behind the UI, AppController.swift:1268-1273) and it matters
/// more on iOS, where a web view outside the hierarchy — or squeezed to
/// 0x0, or hidden — can have its timers, rendering and geometry throttled
/// or suspended, which would break the send script's visibility checks
/// and starve the poll. The host container takes no touches and is hidden
/// from accessibility, so the pages behind the UI can never be tapped,
/// scrolled or read out by VoiceOver; the web views themselves are not
/// modified (no alpha, no interaction flags), so they come back to the
/// account screen exactly as they left it.
///
/// Consequences, enforced here rather than discovered by the user:
/// - Close and History are disabled while running. Either would unmount
///   the web views mid-answer. Cancel is always available instead.
/// - "Continue in account" waits until the session is over, for the same
///   reason — jumping into one account would strand the others.
struct GroupChatsView: View {
    @EnvironmentObject private var store: AccountStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var engine = GroupChatEngine()
    @State private var selectedIDs: Set<UUID> = []
    @State private var prompt: String = ""
    @FocusState private var promptFocused: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                GroupWebViewHost(webViews: engine.mountedWebViews)
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(uiColor: .systemGroupedBackground))
            }
            .navigationTitle("Group Chats")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color(uiColor: .systemGroupedBackground), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .disabled(engine.isRunning)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink {
                        GroupChatHistoryView(engine: engine, onContinue: continueInAccount)
                    } label: {
                        Label("History", systemImage: "clock.arrow.circlepath")
                    }
                    .disabled(engine.isRunning)
                }
            }
            .onAppear {
                // An account deleted since this screen last saw it must not
                // linger in the selection count.
                selectedIDs = selectedIDs.filter { store.account(id: $0) != nil }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if engine.participants.isEmpty {
            composeScreen
        } else {
            resultsScreen
        }
    }

    // MARK: - Compose

    private var composeScreen: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if store.accounts.count < GroupChatEngine.minParticipants {
                    needsAccountsCard
                } else {
                    accountPicker
                    promptEditor
                    honestNotes
                    sendButton
                }
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("One prompt, several accounts")
                .font(.title2.weight(.bold))
            Text("Ask the same thing everywhere at once and compare the answers. Like the Mac app, the prompt goes into each account's chat that is already open — it does not start a new chat.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var needsAccountsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("You need at least two accounts", systemImage: "person.2")
                .font(.body.weight(.semibold))
            Text("Add another account on the dashboard, then come back — a group chat with one member is just a chat.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .appCard()
    }

    private var accountPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Accounts")
                    .font(.headline)
                Spacer()
                Text("\(selectedIDs.count) of \(GroupChatEngine.maxParticipants) max")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                ForEach(Array(store.accounts.enumerated()), id: \.element.id) { index, account in
                    accountRow(account)
                    if index < store.accounts.count - 1 {
                        Divider().padding(.leading, 64)
                    }
                }
            }
            .appCard()
            Text("Up to four, and two or three is the sweet spot: every account is a full desktop muse.ai running at once, which is real memory on a phone.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func accountRow(_ account: MuseAccount) -> some View {
        let isSelected = selectedIDs.contains(account.id)
        let isBlocked = !isSelected && selectedIDs.count >= GroupChatEngine.maxParticipants
        return Button {
            if isSelected {
                selectedIDs.remove(account.id)
            } else if !isBlocked {
                selectedIDs.insert(account.id)
            }
        } label: {
            HStack(spacing: 12) {
                AccountAvatar(account: account, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(account.email ?? (account.isLoggedIn ? "Logged in" : "Not logged in yet"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.accentColor : Color(uiColor: .systemGray3))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
            .opacity(isBlocked ? 0.45 : 1)
        }
        .buttonStyle(.plain)
        .disabled(isBlocked)
        .accessibilityLabel("\(account.name), \(isSelected ? "selected" : "not selected")")
        .accessibilityHint(isBlocked ? "Four accounts is the maximum" : "")
    }

    private var promptEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Prompt")
                .font(.headline)
            ZStack(alignment: .topLeading) {
                if prompt.isEmpty {
                    Text("What should every account answer?")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 16)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $prompt)
                    .font(.body)
                    .focused($promptFocused)
                    .frame(minHeight: 110)
                    .padding(8)
                    .scrollContentBackground(.hidden)
            }
            .appCard()
        }
    }

    /// The fine print, before the button rather than after a surprise.
    private var honestNotes: some View {
        VStack(alignment: .leading, spacing: 8) {
            noteRow("bubble.left.and.bubble.right",
                    "Sent into each account's open chat, exactly as typed. If an account is sitting on Spaces or settings, it is taken to muse.ai home first.")
            noteRow("pencil.slash",
                    "An account with an unsent draft in its chat box is skipped, never overwritten.")
            noteRow("iphone",
                    "Keep this screen open while answers come in. Accounts start one after another, then answer in parallel; iOS can still reclaim a page under memory pressure, and that account will say so instead of hanging.")
            noteRow("gauge",
                    "Every account spends its own quota.")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .appCard()
    }

    private func noteRow(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 18)
                .padding(.top, 2)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var canSend: Bool {
        !engine.isRunning
            && selectedIDs.count >= GroupChatEngine.minParticipants
            && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var sendButton: some View {
        Button {
            promptFocused = false
            // Re-read the store at tap time, in dashboard order: an account
            // deleted or renamed since it was ticked is handled as it is
            // now, not as it was.
            let accounts = store.accounts.filter { selectedIDs.contains($0.id) }
            engine.start(prompt: prompt, accounts: accounts, store: store)
        } label: {
            Label("Send to \(selectedIDs.count) accounts", systemImage: "paperplane.fill")
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .disabled(!canSend)
    }

    // MARK: - Results

    private var resultsScreen: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Prompt")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                    Text(engine.currentPrompt)
                        .font(.body.weight(.medium))
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .appCard()

                if engine.isRunning {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Working — keep this screen open. Answers appear as each account finishes; one account failing never stops the others.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button(role: .destructive) {
                        engine.cancel()
                    } label: {
                        Label("Stop waiting", systemImage: "stop.circle")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                }

                ForEach(engine.participants) { participant in
                    GroupChatResultCard(
                        participant: participant,
                        account: store.account(id: participant.accountID),
                        canContinue: !engine.isRunning,
                        onContinue: continueInAccount
                    )
                }

                if !engine.isRunning {
                    Button {
                        engine.reset()
                        prompt = ""
                    } label: {
                        Label("New group chat", systemImage: "plus.bubble")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(16)
        }
    }

    /// Close the cover, then select the account. The delay is the point:
    /// selecting immediately would make ContentView push the account
    /// screen and grab a WKWebView that is still attached inside this
    /// cover's hierarchy mid-dismissal — UIKit would reparent it, but the
    /// dismissal animation and the navigation push would fight over the
    /// same view. Half a second lets the cover finish leaving first. The
    /// store is captured directly (it outlives this view), and the account
    /// is re-checked because it could have been deleted in the meantime.
    private func continueInAccount(_ accountID: UUID) {
        guard !engine.isRunning, store.account(id: accountID) != nil else { return }
        let store = self.store
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 550_000_000)
            guard store.account(id: accountID) != nil else { return }
            store.selectAccount(id: accountID)
        }
    }
}

// MARK: - Result card

/// One account's answer. Used live and, through a participant rebuilt from
/// the stored record, in history — one card design, no drift.
private struct GroupChatResultCard: View {
    let participant: GroupChatParticipant
    let account: MuseAccount?
    let canContinue: Bool
    let onContinue: (UUID) -> Void

    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if let account {
                    AccountAvatar(account: account, size: 36, showsStatus: false)
                } else {
                    Circle()
                        .fill(Color(hex: participant.colorHex))
                        .frame(width: 36, height: 36)
                        .overlay(
                            Text(String(participant.accountName.first ?? "?").uppercased())
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                        )
                }
                Text(participant.accountName)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 8)
                statusPill
            }

            if !participant.text.isEmpty {
                Text(participant.text)
                    .font(.body)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if !participant.status.isTerminal {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(participant.progress.isEmpty ? participant.status.label + "…" : participant.progress)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if let error = participant.error, !error.isEmpty {
                Label(error, systemImage: participant.status == .needsLogin ? "person.crop.circle.badge.exclamationmark" : "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(participant.status == .cancelled ? Color.secondary : Color.orange)
            }

            if !participant.text.isEmpty || (account != nil && participant.status.isTerminal) {
                HStack(spacing: 10) {
                    if !participant.text.isEmpty {
                        Button {
                            UIPasteboard.general.string = participant.text
                            copied = true
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 1_600_000_000)
                                copied = false
                            }
                        } label: {
                            Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    if account != nil {
                        Button {
                            onContinue(participant.accountID)
                        } label: {
                            Label("Continue in account", systemImage: "arrow.up.forward.app")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(!canContinue || !participant.status.isTerminal)
                    }
                    Spacer()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .appCard()
    }

    private var statusPill: some View {
        Text(participant.status.label)
            .font(.caption2.weight(.bold))
            .foregroundStyle(statusColor)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(statusColor.opacity(0.13)))
    }

    private var statusColor: Color {
        switch participant.status {
        case .preparing, .sending, .waiting: return .blue
        case .done: return .green
        case .needsLogin, .timedOut: return .orange
        case .failed: return .red
        case .cancelled: return .secondary
        }
    }
}

// MARK: - History

private struct GroupChatHistoryView: View {
    @ObservedObject var engine: GroupChatEngine
    let onContinue: (UUID) -> Void
    @EnvironmentObject private var store: AccountStore

    var body: some View {
        List {
            if engine.history.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("No group chats yet")
                        .font(.body.weight(.semibold))
                    Text("Finished sessions are kept here on this iPhone — prompt, answers and time only, never sign-in data.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            }
            ForEach(engine.history) { entry in
                NavigationLink {
                    historyDetail(entry)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.prompt)
                            .font(.body.weight(.medium))
                            .lineLimit(2)
                        Text("\(entry.date.formatted(date: .abbreviated, time: .shortened)) · \(entry.results.map(\.accountName).joined(separator: ", "))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 4)
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        engine.deleteHistory(id: entry.id)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !engine.history.isEmpty {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button(role: .destructive) {
                            engine.clearHistory()
                        } label: {
                            Label("Clear all history", systemImage: "trash")
                        }
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                }
            }
        }
    }

    private func historyDetail(_ entry: GroupChatHistoryEntry) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    Text(entry.prompt)
                        .font(.body.weight(.medium))
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .appCard()

                ForEach(Array(entry.results.enumerated()), id: \.offset) { _, result in
                    let account = result.accountID.flatMap { store.account(id: $0) }
                    GroupChatResultCard(
                        participant: GroupChatParticipant(
                            accountID: result.accountID ?? UUID(),
                            accountName: result.accountName,
                            colorHex: account?.colorHex ?? "#8E8E93",
                            status: result.status,
                            text: result.text,
                            progress: "",
                            error: result.error,
                            sentAt: nil
                        ),
                        account: account,
                        canContinue: true,
                        onContinue: onContinue
                    )
                }
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Group chat")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Web view host

/// Keeps the participants' web views in the hierarchy at real size, behind
/// the opaque UI. See the GroupChatsView header for why this exists and
/// why the container — never the web views — is what refuses touches.
private struct GroupWebViewHost: UIViewRepresentable {
    let webViews: [WKWebView]

    func makeUIView(context: Context) -> GroupWebViewContainer {
        GroupWebViewContainer()
    }

    func updateUIView(_ container: GroupWebViewContainer, context: Context) {
        container.setWebViews(webViews)
    }

    static func dismantleUIView(_ container: GroupWebViewContainer, coordinator: ()) {
        container.setWebViews([])
    }
}

private final class GroupWebViewContainer: UIView {
    private var hosted: [WKWebView] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        backgroundColor = .systemGroupedBackground
    }

    required init?(coder: NSCoder) {
        fatalError("GroupWebViewContainer is created in code only")
    }

    func setWebViews(_ newValue: [WKWebView]) {
        guard hosted.count != newValue.count
                || !zip(hosted, newValue).allSatisfy({ pair in pair.0 === pair.1 }) else { return }
        for webView in hosted where !newValue.contains(where: { $0 === webView }) {
            if webView.superview === self { webView.removeFromSuperview() }
        }
        hosted = newValue
        for webView in hosted {
            webView.isHidden = false
            if webView.superview !== self { addSubview(webView) }
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for webView in hosted where webView.frame != bounds {
            webView.frame = bounds
        }
    }
}
