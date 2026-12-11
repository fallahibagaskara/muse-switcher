import SwiftUI
import UIKit

/// One group chat, as an actual chat: the feed flows oldest to newest, the
/// composer sits at the bottom with the desktop's target chips above it
/// ("@All members", "@Muse auto-select", one chip per member), and typing
/// "@" opens a mention picker — the one place this deliberately beats the
/// desktop, which has no autocomplete at all and makes you spell member
/// names from memory.
///
/// Parity notes, where they are not obvious:
/// - Chips are state, not text. Tapping "@Fallahi" selects a target; it
///   never inserts anything into the draft. The selection survives sending
///   (desktop keeps it too) and only resets when the group changes.
/// - Mentions typed in the text are the other targeting route, exactly as
///   on desktop; the picker just spells them for you, spaces and all.
/// - One deliberate fix over desktop: a send that fails keeps the draft.
///   The desktop clears the box before it knows whether the send worked.
///
/// The view owns no group data. Every render re-reads the group from the
/// store, so engine updates stream straight into the feed, a group deleted
/// underneath us becomes an empty state instead of a crash, and the few
/// writes made here (mode, shared context) start from a fresh copy read in
/// the same synchronous step — never a stale one that could clobber a
/// reply the engine just stored.
struct GroupChatThreadView: View {
    let groupID: UUID
    @ObservedObject var engine: GroupChatEngine
    @ObservedObject var groupStore: GroupChatStore
    let onContinue: (UUID) -> Void

    @EnvironmentObject private var store: AccountStore
    @State private var draft: String = ""
    @State private var chipTargetIDs: [UUID] = []
    @State private var autoClaude: Bool = false
    @State private var pinnedToBottom: Bool = true
    @State private var notice: String?
    @State private var showingInfo: Bool = false
    @State private var showingAlert: Bool = false
    @State private var alertTitle: String = ""
    @State private var alertText: String = ""
    @FocusState private var composerFocused: Bool

    private static let bottomID = "group-thread-bottom"
    private static let allModes: [GroupWorkflowMode] = [.parallel, .review, .a2aRelay]

    var body: some View {
        Group {
            if let group = groupStore.group(id: groupID) {
                thread(group)
            } else {
                // Deleted from another screen (or a stale navigation
                // path). Nothing to show, and nothing to crash over.
                ContentUnavailableView(
                    "Group no longer exists",
                    systemImage: "person.2.slash",
                    description: Text("It may have been deleted. Go back to see your other group chats.")
                )
            }
        }
        .alert(alertTitle, isPresented: $showingAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertText)
        }
        .sheet(isPresented: $showingInfo) {
            GroupChatInfoSheet()
        }
    }

    // MARK: - Derived state

    private var isRunningThisGroup: Bool {
        engine.isRunning && engine.runningGroupID == groupID
    }

    private var isRunningOtherGroup: Bool {
        engine.isRunning && engine.runningGroupID != groupID
    }

    /// Members whose account still exists, in group order. Missing members
    /// keep their old messages (snapshot avatar) but get no chip and no
    /// mention entry — you cannot send to an account that is gone.
    private func aliveMembers(_ group: GroupChatGroup) -> [AliveMember] {
        group.members.compactMap { member in
            store.account(id: member.accountID).map { AliveMember(member: member, account: $0) }
        }
    }

    // MARK: - Thread

    private func thread(_ group: GroupChatGroup) -> some View {
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                if !group.isArchive {
                    modeBar(group)
                }
                feed(group, proxy: proxy)
                if group.isArchive {
                    archiveBar
                } else {
                    composer(group)
                }
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(group.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        if !group.isArchive {
                            Button {
                                saveThisRound(group)
                            } label: {
                                Label("Save this round", systemImage: "pin")
                            }
                            .disabled(GroupChatLogic.summarizeLatestRound(messages: group.messages) == nil)
                        }
                        Button {
                            showingInfo = true
                        } label: {
                            Label("How group chats work", systemImage: "info.circle")
                        }
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                }
            }
            .onAppear {
                pruneChips(group)
            }
            .onChange(of: groupID) { _, _ in
                // A different group is a different conversation: targets,
                // draft and scroll pin all start over.
                chipTargetIDs = []
                autoClaude = false
                draft = ""
                notice = nil
                pinnedToBottom = true
            }
            .onChange(of: group.members.map(\.accountID)) { _, memberIDs in
                chipTargetIDs = chipTargetIDs.filter { memberIDs.contains($0) }
            }
            .onChange(of: group.messages.count) { _, _ in
                // Follow new messages when the user is at the bottom, and
                // always follow their own — sending from halfway up the
                // history should still show what you just sent.
                let lastIsMine = groupStore.group(id: groupID)?.messages.last?.isUser ?? false
                if pinnedToBottom || lastIsMine {
                    pinnedToBottom = true
                    scrollToBottom(proxy, animated: true)
                }
            }
            .onChange(of: streamFingerprint(group)) { _, _ in
                // Replies growing in place. No animation: animating every
                // streamed chunk reads as jitter, not smoothness.
                if pinnedToBottom {
                    scrollToBottom(proxy, animated: false)
                }
            }
        }
    }

    /// Cheap "something in the feed changed size" signal: content and
    /// progress lengths plus status words, so a reply streaming in, a
    /// status flipping to done, or a progress line appearing all count.
    /// `utf8.count` on purpose — `String.count` walks the whole string,
    /// and this runs on every render of a feed full of long replies.
    private func streamFingerprint(_ group: GroupChatGroup) -> Int {
        let messages = group.messages.reduce(0) { total, message in
            total + message.content.utf8.count + message.status.label.utf8.count
        }
        let progress = engine.progressByMessage.values.reduce(0) { $0 + $1.utf8.count }
        return messages + progress
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool) {
        // One beat for the new content to lay out; scrolling in the same
        // render that added it lands at the old bottom.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 60_000_000)
            if animated {
                withAnimation(.easeOut(duration: 0.25)) {
                    proxy.scrollTo(Self.bottomID, anchor: .bottom)
                }
            } else {
                proxy.scrollTo(Self.bottomID, anchor: .bottom)
            }
        }
    }

    // MARK: - Mode bar

    /// Desktop's workflow bar, shrunk to one row: the mode (and hop limit
    /// for A2A) behind a menu, its one-line explanation under it, member
    /// count on the right. The editor can set the same things; this is the
    /// quick switch, and it writes through the store the same way.
    private func modeBar(_ group: GroupChatGroup) -> some View {
        let missing = group.members.count - aliveMembers(group).count
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Menu {
                    Section("Collaboration mode") {
                        ForEach(Self.allModes, id: \.self) { mode in
                            Button {
                                setMode(mode)
                            } label: {
                                if mode == group.workflowMode {
                                    Label(mode.label, systemImage: "checkmark")
                                } else {
                                    Text(mode.label)
                                }
                            }
                        }
                    }
                    if group.workflowMode == .a2aRelay {
                        Section("Handoff limit") {
                            ForEach(1...3, id: \.self) { hops in
                                Button {
                                    setMaxRelayHops(hops)
                                } label: {
                                    if hops == group.maxRelayHops {
                                        Label("\(hops) hops", systemImage: "checkmark")
                                    } else {
                                        Text("\(hops) hops")
                                    }
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: modeIcon(group.workflowMode))
                        Text(modeTitle(group))
                            .font(.subheadline.weight(.semibold))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color(uiColor: .secondarySystemGroupedBackground)))
                    .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))
                }
                .disabled(isRunningThisGroup)
                .accessibilityLabel("Collaboration mode: \(modeTitle(group))")

                Spacer(minLength: 8)

                Text(missing > 0
                     ? "\(group.members.count) members · \(missing) missing"
                     : "\(group.members.count) members")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(missing > 0 ? Color.orange : Color.secondary)
                    .lineLimit(1)

                Button {
                    showingInfo = true
                } label: {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel("How group chats work")
            }
            Text(modeHint(group.workflowMode))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func modeTitle(_ group: GroupChatGroup) -> String {
        group.workflowMode == .a2aRelay
            ? "\(group.workflowMode.label) · \(group.maxRelayHops) hops"
            : group.workflowMode.label
    }

    private func modeIcon(_ mode: GroupWorkflowMode) -> String {
        switch mode {
        case .parallel: return "person.2"
        case .review: return "checklist"
        case .a2aRelay: return "arrow.left.arrow.right"
        }
    }

    private func modeHint(_ mode: GroupWorkflowMode) -> String {
        switch mode {
        case .parallel:
            return "All target members respond in parallel."
        case .review:
            return "First member drafts → middle members cross-review → last member finalizes."
        case .a2aRelay:
            return "Members can @ another member in a reply to hand off automatically. Target one member to start a relay — @all leaves nobody to hand off to."
        }
    }

    // MARK: - Feed

    private func feed(_ group: GroupChatGroup, proxy: ScrollViewProxy) -> some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if group.messages.isEmpty {
                    emptyState(group)
                } else {
                    ForEach(group.messages) { message in
                        GroupMessageRow(
                            message: message,
                            account: message.accountID.flatMap { store.account(id: $0) },
                            targetSummary: targetSummary(for: message, in: group),
                            progress: engine.progressByMessage[message.id],
                            isArchive: group.isArchive,
                            isEngineRunning: engine.isRunning,
                            onContinue: onContinue,
                            onSaveContext: { saveContext(message) },
                            onRetry: { retry(message) }
                        )
                        .id(message.id)
                    }
                }
                // The bottom sentinel: scroll target, and the signal that
                // the user came back down. Unpinning is left to the drag
                // gesture below, because this view also disappears when a
                // streaming reply pushes it off screen — and that is
                // exactly when we must NOT stop following.
                Color.clear
                    .frame(height: 1)
                    .id(Self.bottomID)
                    .onAppear { pinnedToBottom = true }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .defaultScrollAnchor(.bottom)
        .scrollDismissesKeyboard(.interactively)
        .simultaneousGesture(
            // Finger travelling down = reading older messages. From that
            // moment the feed stops chasing the bottom until the user
            // scrolls back down or taps the jump button.
            DragGesture(minimumDistance: 24)
                .onChanged { value in
                    if value.translation.height > 24 {
                        pinnedToBottom = false
                    }
                }
        )
        .overlay(alignment: .bottomTrailing) {
            if !pinnedToBottom && !group.messages.isEmpty {
                Button {
                    pinnedToBottom = true
                    scrollToBottom(proxy, animated: true)
                } label: {
                    Image(systemName: "arrow.down")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(.regularMaterial))
                        .overlay(Circle().stroke(Color.primary.opacity(0.1), lineWidth: 1))
                        .shadow(color: Color.black.opacity(0.12), radius: 6, x: 0, y: 2)
                }
                .padding(14)
                .accessibilityLabel("Jump to latest message")
            }
        }
    }

    private func emptyState(_ group: GroupChatGroup) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: -10) {
                ForEach(aliveMembers(group).prefix(6)) { alive in
                    AccountAvatar(account: alive.account, size: 44, showsStatus: false)
                        .overlay(Circle().stroke(Color(uiColor: .systemGroupedBackground), lineWidth: 2))
                }
            }
            Text(group.isArchive ? "Nothing was kept from this chat" : "Ask a question below")
                .font(.headline)
            Text(group.isArchive
                 ? "This archived entry has no messages."
                 : "Type @ to mention a specific member, use @Muse auto-select to route by remaining quota, or send to all members — no mention means everyone answers.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 40)
    }

    /// "To Fallahi, Greg" under your own bubble — only when the message
    /// went to some of the group. Everyone is the default and saying so
    /// under every message is noise. Deleted targets simply drop out of
    /// the list; their replies still carry their snapshot names.
    private func targetSummary(for message: GroupChatMessage, in group: GroupChatGroup) -> String? {
        guard message.isUser, !message.targets.isEmpty else { return nil }
        if Set(message.targets) == Set(group.members.map(\.accountID)) { return nil }
        let names = message.targets.compactMap { store.account(id: $0)?.name }
        guard !names.isEmpty else { return nil }
        return "To " + names.joined(separator: ", ")
    }

    private var archiveBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "archivebox")
                .foregroundStyle(.secondary)
            Text("Archived group chat — read-only. It is kept for the answers, not for sending; start a new group to ask these accounts again.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

// MARK: - Composer, chips and mention picker

extension GroupChatThreadView {

    private func composer(_ group: GroupChatGroup) -> some View {
        let alive = aliveMembers(group)
        let token = isRunningThisGroup ? nil : mentionToken()
        let candidates = token.map { mentionCandidates(alive: alive, query: $0.query) } ?? []
        return VStack(spacing: 8) {
            if let notice {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text(notice)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
            }

            if isRunningThisGroup {
                runningBar
            } else if isRunningOtherGroup {
                composerNote(
                    "hourglass",
                    "Another group chat is running. Draft here if you like — sending unlocks when that round finishes."
                )
            } else if alive.isEmpty {
                composerNote(
                    "person.2.slash",
                    "None of this group's accounts still exist, so there is nobody to send to. Edit the group to add accounts back."
                )
            }

            if let token, !candidates.isEmpty {
                mentionPicker(candidates, token: token)
            }

            chipRow(alive)
                .disabled(isRunningThisGroup || alive.isEmpty)
                .opacity(isRunningThisGroup || alive.isEmpty ? 0.5 : 1)

            inputRow(group, alive: alive)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        .animation(.easeInOut(duration: 0.15), value: candidates.map(\.id))
    }

    private var runningBar: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
            Text("Working — keep this screen open. Up to \(GroupChatEngine.maxConcurrent) accounts answer at once, the rest queue. The composer unlocks when the round ends.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(role: .destructive) {
                engine.cancel()
            } label: {
                Label("Stop", systemImage: "stop.circle")
                    .font(.caption.weight(.bold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private func composerNote(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.orange)
                .padding(.top, 1)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    // MARK: Chips

    /// The desktop chip row, same semantics: "@All members" is what an
    /// empty selection means (tapping it clears everything), the auto
    /// chip and member chips toggle independently, and none of them touch
    /// the draft text.
    private func chipRow(_ alive: [AliveMember]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(
                    title: "@All members",
                    systemImage: "person.2",
                    account: nil,
                    isActive: chipTargetIDs.isEmpty && !autoClaude
                ) {
                    chipTargetIDs = []
                    autoClaude = false
                }
                chip(
                    title: "@Muse auto-select",
                    systemImage: "bolt.fill",
                    account: nil,
                    isActive: autoClaude
                ) {
                    autoClaude.toggle()
                }
                ForEach(alive) { member in
                    chip(
                        title: "@\(member.account.name)",
                        systemImage: nil,
                        account: member.account,
                        isActive: chipTargetIDs.contains(member.account.id)
                    ) {
                        toggleChip(member.account.id)
                    }
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 1)
        }
    }

    private func chip(
        title: String,
        systemImage: String?,
        account: MuseAccount?,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let account {
                    AccountAvatar(account: account, size: 18, showsStatus: false)
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(.caption2.weight(.bold))
                }
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(isActive ? Color.white : Color.primary)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(
                Capsule().fill(isActive ? Color.accentColor : Color.primary.opacity(0.07))
            )
            .overlay(
                Capsule().stroke(isActive ? Color.clear : Color.primary.opacity(0.08), lineWidth: 1)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isActive ? [.isSelected] : [])
    }

    private func toggleChip(_ accountID: UUID) {
        if let index = chipTargetIDs.firstIndex(of: accountID) {
            chipTargetIDs.remove(at: index)
        } else {
            chipTargetIDs.append(accountID)
        }
    }

    private func pruneChips(_ group: GroupChatGroup) {
        let memberIDs = group.members.map(\.accountID)
        chipTargetIDs = chipTargetIDs.filter { memberIDs.contains($0) }
    }

    // MARK: Mention picker

    /// The "@…" being typed at the very end of the draft, if there is one.
    ///
    /// End of text only, honestly: iOS 17's TextEditor does not expose the
    /// cursor, so a mention typed into the middle of an existing draft
    /// gets no picker (it still works when sent — the parser reads the
    /// whole text). What is handled properly:
    /// - An email never triggers it: a letter, digit or "_" right before
    ///   the "@" means it belongs to a word, not a mention.
    /// - The query may contain spaces, because member names do. Typing
    ///   "@Fallahi Ba" keeps filtering instead of dismissing the picker
    ///   at the space, which is where naive implementations give up.
    /// - A newline ends it, and so does a query so long it cannot be a
    ///   name any more.
    private func mentionToken() -> MentionToken? {
        guard let at = draft.lastIndex(of: "@") else { return nil }
        if at > draft.startIndex {
            let before = draft[draft.index(before: at)]
            if before.isLetter || before.isNumber || before == "_" { return nil }
        }
        let query = String(draft[draft.index(after: at)...])
        if query.contains("\n") || query.count > 60 { return nil }
        return MentionToken(atIndex: at, query: query)
    }

    /// Who the query could still mean. Members first — mentioning a person
    /// is why you typed "@" — then @all and @Muse.
    ///
    /// Matching: a query without spaces may hit anywhere in a name
    /// ("@bag" finds "Fallahi Bagaskara"); once it contains a space it
    /// must be a prefix of the full name. That second rule is what makes
    /// the picker get out of the way: "@Fallahi please check this" is a
    /// finished sentence, not a name being typed, and no name starts
    /// with it. @all and @Muse only ever match as prefixes, so "@l"
    /// does not offer @all.
    private func mentionCandidates(alive: [AliveMember], query: String) -> [MentionCandidate] {
        let needle = query.lowercased()
        func memberMatches(_ name: String) -> Bool {
            if needle.isEmpty { return true }
            let haystack = name.lowercased()
            return needle.contains(" ") ? haystack.hasPrefix(needle) : haystack.contains(needle)
        }
        var result: [MentionCandidate] = alive
            .filter { memberMatches($0.account.name) }
            .map { .member($0) }
        if "all".hasPrefix(needle) { result.append(.all) }
        if "muse".hasPrefix(needle) { result.append(.muse) }
        return result
    }

    private func mentionPicker(_ candidates: [MentionCandidate], token: MentionToken) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(candidates.enumerated()), id: \.element.id) { index, candidate in
                    Button {
                        insertMention(candidate.insertedName, replacing: token)
                    } label: {
                        mentionRow(candidate)
                    }
                    .buttonStyle(.plain)
                    if index < candidates.count - 1 {
                        Divider().padding(.leading, 56)
                    }
                }
            }
        }
        .frame(maxHeight: 216)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.08), radius: 10, x: 0, y: 3)
    }

    private func mentionRow(_ candidate: MentionCandidate) -> some View {
        HStack(spacing: 10) {
            switch candidate {
            case .member(let alive):
                AccountAvatar(account: alive.account, size: 32, showsStatus: false)
            case .all:
                mentionIcon("person.2.fill", color: .indigo)
            case .muse:
                mentionIcon("bolt.fill", color: .blue)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("@\(candidate.insertedName)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(candidate.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private func mentionIcon(_ systemImage: String, color: Color) -> some View {
        Circle()
            .fill(color.opacity(0.15))
            .frame(width: 32, height: 32)
            .overlay(
                Image(systemName: systemImage)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(color)
            )
    }

    /// Replace the half-typed token with the exact name plus a space, so
    /// "@Fallahi Ba" becomes "@Fallahi Bagaskara " — the parser downstream
    /// sees the full name it needs, spaces included, and the user just
    /// keeps typing the question.
    private func insertMention(_ name: String, replacing token: MentionToken) {
        draft = String(draft[..<token.atIndex]) + "@\(name) "
        composerFocused = true
    }

    // MARK: Input

    private func inputRow(_ group: GroupChatGroup, alive: [AliveMember]) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            ZStack(alignment: .topLeading) {
                if draft.isEmpty {
                    Text("Message the group… @member, @all, or @Muse")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 11)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $draft)
                    .font(.body)
                    .focused($composerFocused)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .frame(height: editorHeight)
            }
            .background(
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .stroke(Color.primary.opacity(0.09), lineWidth: 1)
            )
            .disabled(isRunningThisGroup || alive.isEmpty)
            .opacity(isRunningThisGroup ? 0.55 : 1)

            Button {
                send(group)
            } label: {
                Image(systemName: "arrow.up")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(canSend(alive: alive) ? Color.accentColor : Color(uiColor: .systemGray3)))
            }
            .disabled(!canSend(alive: alive))
            .padding(.bottom, 1)
            .accessibilityLabel("Send to group")
        }
    }

    private func canSend(alive: [AliveMember]) -> Bool {
        !engine.isRunning
            && !alive.isEmpty
            && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// TextEditor is greedy and does not grow with its content, so the
    /// height is estimated: explicit newlines plus soft wrapping at
    /// roughly 36 characters a line, one to five lines, then it scrolls
    /// inside itself like every other chat composer.
    private var editorHeight: CGFloat {
        let lines = draft.components(separatedBy: "\n").reduce(0) { total, line in
            total + max(1, (line.count + 35) / 36)
        }
        return CGFloat(min(max(lines, 1), 5)) * 22 + 18
    }

    // MARK: Actions

    private func send(_ group: GroupChatGroup) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !engine.isRunning else { return }
        // Chips re-checked against the group as it is now: a member
        // removed in the editor a moment ago must not be sent to.
        let memberIDs = group.members.map(\.accountID)
        let targets = chipTargetIDs.filter { memberIDs.contains($0) }
        if let error = engine.send(
            groupID: groupID,
            text: text,
            chipTargetIDs: targets,
            autoClaude: autoClaude,
            accounts: store,
            groups: groupStore
        ) {
            // The draft stays exactly as typed. Losing a long question to
            // a validation error is the desktop behaviour we came here
            // to fix, not copy.
            showAlert(title: "Not sent", text: "\(error)\n\nYour draft is still here.")
        } else {
            draft = ""
            pinnedToBottom = true
            composerFocused = false
            // Chips deliberately keep their selection, like desktop:
            // asking the same two members a follow-up is the common case.
        }
    }

    private func retry(_ message: GroupChatMessage) {
        if let error = engine.retry(
            groupID: groupID,
            messageID: message.id,
            accounts: store,
            groups: groupStore
        ) {
            showAlert(title: "Could not retry", text: error)
        } else {
            pinnedToBottom = true
        }
    }

    private func setMode(_ mode: GroupWorkflowMode) {
        guard var fresh = groupStore.group(id: groupID), fresh.workflowMode != mode else { return }
        fresh.workflowMode = mode
        fresh.maxRelayHops = min(max(fresh.maxRelayHops, 1), 3)
        groupStore.updateGroup(fresh)
        groupStore.save()
    }

    private func setMaxRelayHops(_ hops: Int) {
        guard var fresh = groupStore.group(id: groupID) else { return }
        fresh.maxRelayHops = min(max(hops, 1), 3)
        groupStore.updateGroup(fresh)
        groupStore.save()
    }

    /// Desktop's pin, byte for byte: "[Name] " plus the first 600
    /// characters of the reply.
    private func saveContext(_ message: GroupChatMessage) {
        appendSharedContext("[\(message.senderName)] \(String(message.content.prefix(600)))")
    }

    private func saveThisRound(_ group: GroupChatGroup) {
        guard let summary = GroupChatLogic.summarizeLatestRound(messages: group.messages) else { return }
        appendSharedContext(summary)
    }

    /// Append to the shared context the desktop way: blank line between
    /// entries, and when it outgrows 8,000 characters the OLDEST end is
    /// what falls off. Read-modify-write in one synchronous step on the
    /// main actor, so an engine update can never slip between the read
    /// and the write and be overwritten. The knowledge cache is dropped
    /// afterwards or members would keep answering from the old context.
    private func appendSharedContext(_ snippet: String) {
        let trimmed = snippet.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var fresh = groupStore.group(id: groupID) else { return }
        let previous = fresh.sharedContext.trimmingCharacters(in: .whitespacesAndNewlines)
        let combined = previous.isEmpty ? trimmed : "\(previous)\n\n\(trimmed)"
        fresh.sharedContext = String(combined.suffix(8000))
        groupStore.updateGroup(fresh)
        groupStore.save()
        engine.invalidateKnowledge(groupID: groupID)
        showNotice("Saved to shared context")
    }

    private func showNotice(_ text: String) {
        notice = text
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            if notice == text { notice = nil }
        }
    }

    private func showAlert(title: String, text: String) {
        alertTitle = title
        alertText = text
        showingAlert = true
    }
}

// MARK: - Picker types

/// A member whose account still exists, paired so the role from the group
/// and the name/avatar from the store travel together.
private struct AliveMember: Identifiable {
    let member: GroupChatMember
    let account: MuseAccount
    var id: UUID { account.id }
}

private struct MentionToken {
    let atIndex: String.Index
    let query: String
}

private enum MentionCandidate: Identifiable {
    case member(AliveMember)
    case all
    case muse

    var id: String {
        switch self {
        case .member(let alive): return alive.account.id.uuidString
        case .all: return "mention-all"
        case .muse: return "mention-Muse"
        }
    }

    /// What lands in the draft after the "@" — for a member, their exact
    /// current name, which is the only spelling the parser promises to
    /// recognise.
    var insertedName: String {
        switch self {
        case .member(let alive): return alive.account.name
        case .all: return "all"
        case .muse: return "Muse"
        }
    }

    var subtitle: String {
        switch self {
        case .member(let alive):
            if let role = alive.member.role?.trimmingCharacters(in: .whitespacesAndNewlines),
               !role.isEmpty {
                return role
            }
            return alive.account.email ?? "Member"
        case .all:
            return "Everyone in the group"
        case .muse:
            return "Auto-select by remaining quota"
        }
    }
}

// MARK: - Message row

/// One message. Yours is a gradient bubble on the right; a member's is a
/// full-width card, because replies are long, get selected and copied, and
/// carry status, stage and actions that a bubble would strangle.
private struct GroupMessageRow: View {
    let message: GroupChatMessage
    let account: MuseAccount?
    let targetSummary: String?
    let progress: String?
    let isArchive: Bool
    let isEngineRunning: Bool
    let onContinue: (UUID) -> Void
    let onSaveContext: () -> Void
    let onRetry: () -> Void

    @State private var copied = false

    var body: some View {
        if message.isUser {
            userBubble
        } else {
            assistantCard
        }
    }

    // MARK: Yours

    private var userBubble: some View {
        HStack(alignment: .bottom, spacing: 0) {
            Spacer(minLength: 48)
            VStack(alignment: .trailing, spacing: 4) {
                Text(message.content)
                    .font(.body)
                    .foregroundStyle(.white)
                    .textSelection(.enabled)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 11)
                    .background(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(AppTheme.heroGradient)
                    )
                    .shadow(color: Color.black.opacity(0.08), radius: 6, x: 0, y: 2)
                Text([targetSummary, timeText].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    // MARK: A member's

    private var assistantCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            content
            if let error = message.error?.trimmingCharacters(in: .whitespacesAndNewlines),
               !error.isEmpty {
                Label(
                    error,
                    systemImage: message.status == .needsLogin
                        ? "person.crop.circle.badge.exclamationmark"
                        : "exclamationmark.triangle"
                )
                .font(.caption)
                .foregroundStyle(message.status == .cancelled ? Color.secondary : Color.orange)
                .fixedSize(horizontal: false, vertical: true)
            }
            if showsActions {
                actions
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .appCard()
        // Queued reads as not-yet-started at arm's length, before you get
        // anywhere near the pill.
        .opacity(message.status == .queued ? 0.72 : 1)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            if let account {
                AccountAvatar(account: account, size: 36, showsStatus: false)
            } else {
                SnapshotAvatar(name: message.senderName, colorHex: message.colorHex, size: 36)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(message.senderName)
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                    if account == nil {
                        Text("account deleted")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                if !badges.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(badges, id: \.self) { badge in
                            Text(badge)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                                .lineLimit(1)
                        }
                    }
                }
                Text(timeText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            GroupStatusPill(status: message.status)
        }
    }

    /// Stage ("Draft", "Review", "Final", a handoff label) and the
    /// auto-select marker, like the desktop badges. The raw hop depth only
    /// shows when there is no stage label to say it better — both at once
    /// would just repeat itself.
    private var badges: [String] {
        var result: [String] = []
        if let stage = message.stageLabel?.trimmingCharacters(in: .whitespacesAndNewlines),
           !stage.isEmpty {
            result.append(stage)
        } else if let hop = message.hopDepth, hop > 0 {
            result.append("Handoff \(hop)")
        }
        if message.autoRouted {
            result.append("Auto-selected")
        }
        return result
    }

    @ViewBuilder
    private var content: some View {
        if !message.content.isEmpty {
            Text(message.content)
                .font(.body)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            if !message.status.isTerminal, let progressText {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(progressText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } else if message.status == .queued {
            Label(
                "Queued — starts when a slot frees up. Only \(GroupChatEngine.maxConcurrent) accounts run at once, so nobody is left fighting for memory.",
                systemImage: "hourglass"
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        } else if !message.status.isTerminal {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(progressText ?? "\(message.status.label)…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if (message.error ?? "").isEmpty {
            Text("No reply came back.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var progressText: String? {
        guard let progress else { return nil }
        let trimmed = progress.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    // MARK: Actions

    private var canRetry: Bool {
        !isArchive && [.failed, .needsLogin, .timedOut].contains(message.status)
    }

    private var showsActions: Bool {
        message.status.isTerminal && (!message.content.isEmpty || canRetry || account != nil)
    }

    /// A scrolling row rather than a plain HStack: Copy + Save context +
    /// Continue in account do not honestly fit a small iPhone, and
    /// truncating the labels to pretend otherwise helps nobody.
    private var actions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if canRetry {
                    Button {
                        onRetry()
                    } label: {
                        Label("Retry", systemImage: "arrow.clockwise")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(isEngineRunning)
                }
                if !message.content.isEmpty {
                    Button {
                        UIPasteboard.general.string = message.content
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

                    if !isArchive {
                        Button {
                            onSaveContext()
                        } label: {
                            Label("Save context", systemImage: "pin")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                if let account {
                    Button {
                        onContinue(account.id)
                    } label: {
                        Label("Continue in account", systemImage: "arrow.up.forward.app")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    // Not while anything is running: the pages are mounted
                    // behind this screen, and jumping into one account
                    // would strand the rest mid-answer.
                    .disabled(isEngineRunning)
                }
            }
            .padding(.vertical, 1)
        }
    }

    private var timeText: String {
        if Calendar.current.isDateInToday(message.date) {
            return message.date.formatted(date: .omitted, time: .shortened)
        }
        return message.date.formatted(date: .abbreviated, time: .shortened)
    }
}

// MARK: - The honest notes

/// Everything about group chats that would otherwise be discovered the
/// annoying way, one tap from the thread instead of buried in a README.
private struct GroupChatInfoSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    section("Where your message goes", [
                        ("bubble.left.and.bubble.right",
                         "Into each account's chat that is already open — it does not start a new chat. An account sitting on a page without a chat box, like Spaces or settings, is taken to muse.ai home first."),
                        ("pencil.slash",
                         "An account with an unsent draft in its chat box is skipped, never overwritten. Its card says so, and Retry works once you have sent or cleared that draft."),
                        ("iphone",
                         "Keep this screen open while a round runs. The accounts' pages stay alive behind it; leaving can strand answers halfway."),
                        ("hourglass",
                         "At most \(GroupChatEngine.maxConcurrent) accounts run at the same time — every one is a full desktop muse.ai, which is real memory on a phone. The rest queue and start as slots free up."),
                        ("gauge",
                         "Every account that answers spends its own quota.")
                    ])
                    section("Who answers", [
                        ("at",
                         "No mention and no chips selected means all members. Chips above the composer pick targets without touching your text; mentions in the text work too — type @ and choose, names with spaces included."),
                        ("bolt",
                         "@Muse auto-select routes to the member with the most quota left, instead of asking everyone."),
                        ("arrow.left.arrow.right",
                         "A2A handoff needs someone left to hand off to: @all will not relay, because everyone is already in. Target one member to start a relay, and they can @ the next member themselves.")
                    ])
                    section("Modes and context", [
                        ("person.2",
                         "Parallel: all target members answer the same question. Review flow: the first member drafts, the middle members cross-review, the last one finalizes — member order is the pipeline."),
                        ("pin",
                         "Save context keeps the start of a reply in the group's shared context, and Save this round keeps a summary of the latest answers. Members are given that context with later messages; the oldest entries fall off once it grows past 8,000 characters.")
                    ])
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("How group chats work")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func section(_ title: String, _ notes: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: note.0)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 18)
                            .padding(.top, 2)
                        Text(note.1)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .appCard()
        }
    }
}
