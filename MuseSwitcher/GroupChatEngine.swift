import Foundation
import UIKit
import WebKit

/// Group Chats for iPhone: one prompt, several accounts, the replies side
/// by side. A port of the desktop fork's group chat (v1.7.3), honest about
/// what that feature actually is and what a phone can and cannot do.
///
/// How desktop really works (macos/Sources/AppController.swift:3188-3545,
/// MuseScripts.swift:1064-2079), because the port follows it:
/// - There is no API. The prompt is typed into the composer of the chat
///   that is ALREADY OPEN in each account's WKWebView (React value-tracker
///   trick + input events, then the page's own Send button, Enter as
///   fallback) and the reply is read back out of the DOM. It is not a new
///   chat, on desktop either — `newChatSelectors` exist in the adapter but
///   the group send path never uses them.
/// - Before sending, the script snapshots a baseline (existing message
///   texts/elements, prompt needles, busy-word counts, a MutationObserver)
///   into `window.__museGroupJobs[jobId]`. Native then polls a second
///   script every 450 ms: it finds the new user turn, extracts what came
///   after it, strips status chrome ("Thinking…", 正在搜索, timestamps),
///   and calls it done when the text has been stable 4.5-9 s with no stop
///   button / busy words / DOM mutations / active chat POST (30 s hard
///   cap). The script itself errors at 95 s with no reply text (async
///   agent), 20 s if the message never left the composer, and reports
///   401/403/429 from the fetch hook when it saw them.
/// - Desktop keeps group web views unhidden behind its UI so WebKit does
///   not throttle them (AppController.swift:1268-1273), runs members in
///   parallel, and has no member cap beyond the warm-view settings.
///
/// What iOS does differently, and why:
/// - At most 4 accounts, 2-3 recommended. Every participant is a full
///   desktop muse.ai in its own web content process; on a phone that is
///   real memory, and iOS kills web processes under pressure (the poll
///   then stops answering and that account fails cleanly — the others
///   carry on). Desktop's "no cap" would be a lie here.
/// - Starts are staggered ~0.8 s apart so four cold page loads do not hit
///   the network and CPU in the same instant; after that everyone sends
///   and polls in parallel (700 ms polls — the poll script scans the DOM,
///   and four of those every 450 ms is needless heat). Not perfect
///   parallelism, and the UI does not claim it is.
/// - A web view sitting on Spaces / Library / settings has no composer.
///   Desktop just errors after ~10 s; on a phone, where the account is
///   almost always wherever the user left it, that would fail constantly,
///   so after a few seconds with no composer this navigates that account
///   to muse.ai home and tries again. That does move the account off
///   the page it was on — the UI says so before sending.
/// - An unsent draft in the composer is never overwritten: desktop's
///   script replaces composer text blindly, so this probes first and
///   fails that account with a clear message instead.
/// - Desktop auto-reloads and RESENDS once when a message looks stuck in
///   "sending" (仍在发送中). That can deliver the prompt twice, so iOS
///   reports the stall and lets the user look. No automatic resend, ever:
///   a lost evaluateJavaScript result is also checked against the in-page
///   job record before any retry, for the same reason.
/// - The fetch hook and rAF shim are evaluated into the page just before
///   sending instead of at document start (see GroupChatScripts), and
///   there is no auto-approve detection. Both degrade gracefully.
/// - No @mentions, roles, shared context, review pipeline, A2A relay,
///   auto-routing or external API/CLI members. One prompt, sent as typed,
///   to the accounts picked. Desktop with none of those configured sends
///   exactly the raw prompt too (GroupEngine.swift:128-165).
///
/// The web views are the accounts' own, from WebViewManager — same
/// persistent data store, same login, never a new session. While a session
/// runs, GroupChatsView keeps them mounted at real size behind its opaque
/// UI, the idle timer is held off, and closing the screen is blocked
/// (cancel first): an unmounted or backgrounded WKWebView on iOS gets its
/// timers and rendering throttled or suspended outright, and pretending
/// otherwise would produce mystery timeouts.

enum GroupChatStatus: String, Codable {
    case preparing
    case sending
    case waiting
    case done
    case failed
    case needsLogin
    case timedOut
    case cancelled

    var isTerminal: Bool {
        switch self {
        case .preparing, .sending, .waiting: return false
        case .done, .failed, .needsLogin, .timedOut, .cancelled: return true
        }
    }

    var label: String {
        switch self {
        case .preparing: return "Preparing"
        case .sending: return "Sending"
        case .waiting: return "Waiting for reply"
        case .done: return "Done"
        case .failed: return "Failed"
        case .needsLogin: return "Needs sign-in"
        case .timedOut: return "Timed out"
        case .cancelled: return "Cancelled"
        }
    }
}

/// One account in the running (or just finished) session. Name and color
/// are snapshotted so the card still reads sensibly if the account is
/// renamed or deleted underneath the session.
struct GroupChatParticipant: Identifiable {
    let accountID: UUID
    var accountName: String
    var colorHex: String
    var status: GroupChatStatus = .preparing
    /// The reply so far. Kept on timeout/failure/cancel — a partial answer
    /// is worth more than a clean error.
    var text: String = ""
    /// Transient page status ("Thinking…", "Searching…"), shown only
    /// while there is no real text yet.
    var progress: String = ""
    var error: String?
    var sentAt: Date?

    var id: UUID { accountID }
}

/// One finished session on disk. Prompt, replies, account names and time
/// only — never cookies or tokens.
struct GroupChatHistoryEntry: Identifiable, Codable {
    struct Result: Codable {
        var accountID: UUID?
        var accountName: String
        var status: GroupChatStatus
        var text: String
        var error: String?
    }

    var id: UUID
    var date: Date
    var prompt: String
    var results: [Result]
}

@MainActor
final class GroupChatEngine: ObservableObject {
    /// Four full desktop muse.ai web views is already a lot for a phone;
    /// see the header. The UI explains the cap instead of hiding it.
    static let maxParticipants = 4
    static let minParticipants = 2

    /// Native ceiling per account. The poll script gives up at 95 s when
    /// no reply text ever appears, but text that keeps changing (a long
    /// agent task streaming progress into the chat) can legitimately run
    /// past desktop's 180 s of polling, so iOS waits 5 minutes and then
    /// keeps whatever partial reply it has.
    private static let pollDeadlineSeconds: TimeInterval = 300

    @Published private(set) var participants: [GroupChatParticipant] = []
    @Published private(set) var isRunning = false
    @Published private(set) var currentPrompt: String = ""
    /// Web views GroupChatsView must keep in the hierarchy, at real size,
    /// for as long as they are listed here.
    @Published private(set) var mountedWebViews: [WKWebView] = []
    @Published private(set) var history: [GroupChatHistoryEntry] = []

    private var webViewsByAccount: [UUID: WKWebView] = [:]
    private var jobIDsByAccount: [UUID: String] = [:]
    private var tasks: [UUID: Task<Void, Never>] = [:]
    /// Identifies the live session. Every state update from a participant
    /// task is checked against it, so a cancelled session's stragglers can
    /// never write into the next one.
    private var activeSessionID: UUID?
    private weak var store: AccountStore?
    private let historyURL: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        self.historyURL = support.appendingPathComponent("group-chats.json")
        loadHistory()
    }

    // MARK: - Session lifecycle

    /// Starts a session. `accounts` must already be the store's current
    /// records (the view re-reads them at tap time, so an account deleted
    /// since it was ticked simply is not here). Returns false without
    /// doing anything if a session is already running or the selection is
    /// out of bounds — the double-send guard lives here, not only in a
    /// disabled button.
    @discardableResult
    func start(prompt: String, accounts: [MuseAccount], store: AccountStore) -> Bool {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        var seen = Set<UUID>()
        let unique = accounts.filter { seen.insert($0.id).inserted }
        guard !isRunning, activeSessionID == nil, !trimmed.isEmpty,
              unique.count >= Self.minParticipants,
              unique.count <= Self.maxParticipants else { return false }

        self.store = store
        let session = UUID()
        activeSessionID = session
        currentPrompt = trimmed
        participants = unique.map {
            GroupChatParticipant(accountID: $0.id, accountName: $0.name, colorHex: $0.colorHex)
        }
        webViewsByAccount = [:]
        jobIDsByAccount = [:]
        mountedWebViews = []
        isRunning = true
        // A locked screen suspends the web views mid-answer. Held only
        // while running; restored on finish and on cancel.
        UIApplication.shared.isIdleTimerDisabled = true

        for (index, account) in unique.enumerated() {
            tasks[account.id] = Task { [weak self] in
                guard let self else { return }
                await self.run(account: account, prompt: trimmed, session: session, staggerIndex: index)
            }
        }
        return true
    }

    /// Stops waiting. Prompts already delivered stay delivered — Muse may
    /// still answer in those chats; this only stops watching, and the UI
    /// says so. Partial replies are kept and the session still lands in
    /// history if anything was actually sent.
    func cancel() {
        guard isRunning else { return }
        // Invalidate the session first: task stragglers check it before
        // every write, so nothing can flip a card back after this.
        activeSessionID = nil
        for task in tasks.values { task.cancel() }
        tasks = [:]
        for index in participants.indices where !participants[index].status.isTerminal {
            participants[index].status = .cancelled
            participants[index].progress = ""
            if participants[index].sentAt != nil {
                participants[index].error = "Stopped watching. The prompt was already sent, so Muse may still answer in that chat."
            }
        }
        cleanupPageJobs()
        finishSession(saveToHistory: participants.contains { $0.sentAt != nil })
    }

    /// Back to the compose screen. Only when idle; the web views unmount
    /// (WebViewManager keeps owning them, pages stay as they are).
    func reset() {
        guard !isRunning else { return }
        participants = []
        currentPrompt = ""
        mountedWebViews = []
        webViewsByAccount = [:]
        jobIDsByAccount = [:]
    }

    private func finishSession(saveToHistory: Bool) {
        isRunning = false
        UIApplication.shared.isIdleTimerDisabled = false
        if saveToHistory, !currentPrompt.isEmpty {
            let entry = GroupChatHistoryEntry(
                id: UUID(),
                date: Date(),
                prompt: currentPrompt,
                results: participants.map {
                    GroupChatHistoryEntry.Result(
                        accountID: $0.accountID,
                        accountName: $0.accountName,
                        status: $0.status,
                        text: $0.text,
                        error: $0.error
                    )
                }
            )
            history.insert(entry, at: 0)
            if history.count > 50 { history = Array(history.prefix(50)) }
            saveHistory()
        }
        // Quota moved for everyone who was actually sent a prompt. The
        // in-page script also refreshes itself after chat traffic; this
        // forced read is what makes the dashboard right when the user
        // goes back. Accounts deleted mid-session are skipped.
        for participant in participants where participant.sentAt != nil {
            guard store?.account(id: participant.accountID) != nil,
                  let webView = webViewsByAccount[participant.accountID],
                  WebViewManager.shared.existingWebView(for: participant.accountID) === webView
            else { continue }
            QuotaService.shared.refresh(accountID: participant.accountID, webView: webView, force: true)
        }
    }

    private func participantReachedTerminal(session: UUID) {
        guard activeSessionID == session, isRunning else { return }
        guard participants.allSatisfy({ $0.status.isTerminal }) else { return }
        activeSessionID = nil
        tasks = [:]
        finishSession(saveToHistory: participants.contains { $0.sentAt != nil })
    }

    /// Disconnects the in-page MutationObservers and drops job records for
    /// a cancelled session, so an abandoned page is not left observing.
    /// (A finished job cleans itself up inside the poll script.)
    private func cleanupPageJobs() {
        for (accountID, jobID) in jobIDsByAccount {
            guard let webView = webViewsByAccount[accountID] else { continue }
            let jobJSON = GroupChatScripts.jsonString(jobID)
            let js = """
            (() => { try {
              const jobs = window.__museGroupJobs || {};
              const job = jobs[\(jobJSON)];
              if (job && job.observer) { try { job.observer.disconnect(); } catch (_) {} }
              delete jobs[\(jobJSON)];
            } catch (_) {} })();
            """
            Task { _ = try? await webView.evaluateJavaScript(js) }
        }
    }

    // MARK: - One account

    private func run(account: MuseAccount, prompt: String, session: UUID, staggerIndex: Int) async {
        defer { participantReachedTerminal(session: session) }

        if staggerIndex > 0 {
            guard await sleep(milliseconds: staggerIndex * 800) else { return }
        }
        guard isCurrent(session) else { return }
        // Deleted between the tap and our turn: do not resurrect its
        // purged data store by creating a web view for it.
        guard let fresh = store?.account(id: account.id) else {
            update(account.id, session: session) {
                $0.status = .failed
                $0.error = "This account was deleted before the prompt could be sent."
            }
            return
        }

        let webView = WebViewManager.shared.webView(for: fresh)
        webViewsByAccount[account.id] = webView
        if !mountedWebViews.contains(where: { $0 === webView }) {
            mountedWebViews.append(webView)
        }
        // Give SwiftUI a beat to actually attach it before we ask the page
        // anything — geometry in a detached web view is not trustworthy,
        // and the send script's visibility checks are all geometry.
        guard await sleep(milliseconds: 300) else { return }

        guard await waitForPage(webView) else {
            guard isCurrent(session) else { return }
            update(account.id, session: session) {
                $0.status = .failed
                $0.error = "muse.ai did not finish loading for this account. Check the connection, open the account once, then try again."
            }
            return
        }
        guard isCurrent(session) else { return }

        await installHooksAndWake(webView)
        if await composerHasDraft(webView) {
            update(account.id, session: session) {
                $0.status = .failed
                $0.error = "This account has an unsent draft in its chat box, so nothing was sent — sending would have replaced it. Open the account, send or clear the draft, then try again."
            }
            return
        }

        update(account.id, session: session) { $0.status = .sending }
        let jobID = "job_" + String(UUID().uuidString.prefix(8))
        jobIDsByAccount[account.id] = jobID
        let sendJs = GroupChatScripts.buildGroupSendJs(
            adapter: GroupChatScripts.museAdapter, jobId: jobID, promptText: prompt
        )

        var outcome = await attemptSend(webView, sendJs: sendJs, jobID: jobID, attempts: 10, session: session)
        if case .noComposer = outcome {
            // Probably Spaces, Library or settings — a page with no chat
            // box. Desktop gives up here; go home and try properly. Only
            // navigate when not already at the root, so a slow-loading
            // main chat is never restarted under itself.
            if webView.url?.path != "/" && webView.url?.path.isEmpty != true {
                update(account.id, session: session) {
                    $0.status = .preparing
                    $0.progress = "No chat box on that page — opening muse.ai home…"
                }
                webView.load(URLRequest(url: WebViewManager.museURL))
                _ = await waitForPage(webView)
                guard isCurrent(session) else { return }
                await installHooksAndWake(webView)
                if await composerHasDraft(webView) {
                    update(account.id, session: session) {
                        $0.status = .failed
                        $0.progress = ""
                        $0.error = "This account has an unsent draft in its chat box, so nothing was sent — sending would have replaced it. Open the account, send or clear the draft, then try again."
                    }
                    return
                }
                update(account.id, session: session) { $0.status = .sending; $0.progress = "" }
            }
            outcome = await attemptSend(webView, sendJs: sendJs, jobID: jobID, attempts: 24, session: session)
        }

        switch outcome {
        case .cancelled:
            return
        case .needsLogin(let message):
            update(account.id, session: session) { $0.status = .needsLogin; $0.error = message }
            return
        case .failed(let message), .noComposer(let message):
            update(account.id, session: session) { $0.status = .failed; $0.error = message }
            return
        case .sent:
            break
        }

        update(account.id, session: session) {
            $0.status = .waiting
            $0.sentAt = Date()
            $0.progress = ""
        }
        await poll(accountID: account.id, accountName: fresh.name, webView: webView, jobID: jobID, session: session)
    }

    private enum SendOutcome {
        case sent
        case noComposer(String)
        case needsLogin(String)
        case failed(String)
        case cancelled
    }

    /// Desktop's send loop (AppController.swift:3459-3472): retry only
    /// `no_composer` / `retry_soon`, anything else is final. One iOS
    /// addition: if an evaluateJavaScript result is lost entirely (web
    /// process hiccup), the in-page job record is checked before retrying
    /// — the record is created before the composer is touched, so its
    /// presence means "may already have sent" and retrying could deliver
    /// the prompt twice.
    private func attemptSend(_ webView: WKWebView, sendJs: String, jobID: String, attempts: Int, session: UUID) async -> SendOutcome {
        var lastNoComposer = "No chat input found on the current page. Please switch to that account's page to check its sign-in status."
        for attempt in 0..<attempts {
            guard isCurrent(session), !Task.isCancelled else { return .cancelled }
            if let result = await evaluateJSON(webView, sendJs, as: SendResult.self) {
                if result.ok == true { return .sent }
                let status = result.status ?? "error"
                let message = Self.nonEmpty(result.error) ?? "Send failed."
                switch status {
                case "no_composer", "retry_soon":
                    lastNoComposer = message
                case "needs_auth", "logged_out":
                    return .needsLogin(message)
                default:
                    return .failed(message)
                }
            } else if await pageHasJob(webView, jobID: jobID) {
                return .sent
            }
            if attempt < attempts - 1 {
                guard await sleep(milliseconds: 500) else { return .cancelled }
            }
        }
        return .noComposer(lastNoComposer)
    }

    private func poll(accountID: UUID, accountName: String, webView: WKWebView, jobID: String, session: UUID) async {
        let pollJs = GroupChatScripts.buildGroupPollJs(
            adapter: GroupChatScripts.museAdapter, jobId: jobID, memberAlias: accountName
        )
        let deadline = Date().addingTimeInterval(Self.pollDeadlineSeconds)
        var consecutiveSilentPolls = 0

        while Date() < deadline {
            guard await sleep(milliseconds: 700) else { return }
            guard isCurrent(session) else { return }
            guard let result = await evaluateJSON(webView, pollJs, as: PollResult.self) else {
                consecutiveSilentPolls += 1
                // ~18 s of silence: the web content process was most
                // likely killed for memory or the page navigated away.
                // Fail this account cleanly; the prompt was delivered, so
                // the answer may still be in the chat itself.
                if consecutiveSilentPolls >= 25 {
                    update(accountID, session: session) {
                        $0.status = .failed
                        $0.progress = ""
                        $0.error = "This account's page stopped responding (iOS may have reclaimed it for memory). The prompt was sent — open the account to see the chat itself."
                    }
                    return
                }
                continue
            }
            consecutiveSilentPolls = 0
            let text = (result.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

            switch result.state ?? "streaming" {
            case "streaming":
                if result.transient == true {
                    update(accountID, session: session) { if $0.text.isEmpty { $0.progress = text } }
                } else if !text.isEmpty {
                    update(accountID, session: session) { $0.text = text; $0.progress = "" }
                }
            case "done":
                update(accountID, session: session) {
                    if !text.isEmpty { $0.text = text }
                    $0.progress = ""
                    $0.status = .done
                }
                return
            case "stalled_retry":
                // Desktop reloads and resends here. iOS will not risk a
                // duplicate prompt; the user can see the chat in one tap.
                update(accountID, session: session) {
                    $0.status = .failed
                    $0.progress = ""
                    $0.error = "The message looks stuck in \"sending\" on this account. It was not resent automatically, to avoid sending it twice — open the account to check the chat."
                }
                return
            case "needs_auth":
                update(accountID, session: session) {
                    $0.status = .needsLogin
                    $0.progress = ""
                    $0.error = Self.nonEmpty(result.error) ?? "This account needs attention on its own page."
                }
                return
            default:
                let message = Self.nonEmpty(result.error) ?? "Reply error."
                update(accountID, session: session) {
                    // The poll script's own timeout wording (95 s with no
                    // reply, 20 s unsent — MuseScripts.swift:2055-2070)
                    // is a timeout, not a generic failure. Partial text,
                    // if any was ever read, stays on the card.
                    $0.status = Self.isTimeoutMessage(message) ? .timedOut : .failed
                    $0.progress = ""
                    $0.error = message
                }
                return
            }
        }

        update(accountID, session: session) {
            $0.status = .timedOut
            $0.progress = ""
            $0.error = $0.text.isEmpty
                ? "No reply after 5 minutes. The prompt was sent — open the account to check the chat."
                : "Still working after 5 minutes, so this may be a partial reply. Open the account to see the rest."
        }
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return value
    }

    /// Matches the verbatim poll script's timeout messages. If the desktop
    /// wording ever changes this only mislabels a timeout as a failure —
    /// the message itself is always shown as-is.
    private static func isTimeoutMessage(_ message: String) -> Bool {
        message.contains("but no new reply was received")
            || message.contains("No new reply detected after sending")
            || message.contains("No send request detected")
            || message.contains("sending was not triggered automatically")
    }

    // MARK: - Page helpers

    /// Waits for a muse.ai page to exist and stop loading. A brand-new
    /// web view has no URL at all until WebViewManager finishes seeding
    /// cookies and starts the first load, so "no URL yet" is a normal
    /// early state, not an error. A page whose loading flag never clears
    /// (long-lived connections can do that) is accepted after 20 s — the
    /// send loop's own retries are the real readiness check.
    private func waitForPage(_ webView: WKWebView) async -> Bool {
        let start = Date()
        while Date().timeIntervalSince(start) < 35 {
            if Task.isCancelled { return false }
            if let url = webView.url, url.host?.hasSuffix("muse.ai") == true {
                if !webView.isLoading { return true }
                if Date().timeIntervalSince(start) > 20 { return true }
            }
            guard await sleep(milliseconds: 250) else { return false }
        }
        return webView.url != nil
    }

    /// Installs the desktop rAF shim + fetch hook into the live page (both
    /// install-guarded; see GroupChatScripts for the honest limits), then
    /// desktop's wake-and-settle: focus/visibility/pageshow events, and a
    /// few extra beats while the page says it is reconnecting
    /// (AppController.swift:3380-3394).
    private func installHooksAndWake(_ webView: WKWebView) async {
        _ = try? await webView.evaluateJavaScript(GroupChatScripts.backgroundRafInitJs)
        _ = try? await webView.evaluateJavaScript(GroupChatScripts.netHookInitJs)
        let connecting = await evaluateJSON(webView, GroupChatScripts.wakeGroupWebViewJs, as: WakeResult.self)?.connecting == true
        _ = await sleep(milliseconds: 380)
        if connecting {
            for _ in 0..<7 {
                guard await sleep(milliseconds: 450) else { return }
                let still = await evaluateJSON(webView, GroupChatScripts.wakeGroupWebViewJs, as: WakeResult.self)?.connecting == true
                if !still { break }
            }
        }
    }

    /// True when the visible chat composer already holds text. Uses the
    /// adapter's own composer selectors and the same rough visibility /
    /// not-a-search-box rules as the send script, but only to answer one
    /// question — it never touches the page.
    private func composerHasDraft(_ webView: WKWebView) async -> Bool {
        let adapterJSON = GroupChatScripts.jsonString(GroupChatScripts.museAdapter)
        let js = """
        (() => { try {
          const adapter = \(adapterJSON);
          const usable = (el) => {
            if (!el || el.disabled || el.readOnly) return false;
            const r = el.getBoundingClientRect();
            if (r.width < 80 || r.height < 16) return false;
            const ph = ((el.getAttribute('placeholder') || el.getAttribute('aria-label') || '') + '').toLowerCase();
            if (/\\b(search|filter)\\b|搜索|筛选/.test(ph)) return false;
            return true;
          };
          for (const sel of (adapter.composerSelectors || [])) {
            try {
              const matched = Array.from(document.querySelectorAll(sel)).filter(usable);
              if (matched.length > 0) {
                matched.sort((a, b) => b.getBoundingClientRect().bottom - a.getBoundingClientRect().bottom);
                const el = matched[0];
                return JSON.stringify({ draft: ((el.value || el.innerText || '') + '').trim().length > 0 });
              }
            } catch (_) {}
          }
          return JSON.stringify({ draft: false });
        } catch (_) { return JSON.stringify({ draft: false }); } })();
        """
        return await evaluateJSON(webView, js, as: DraftResult.self)?.draft == true
    }

    private func pageHasJob(_ webView: WKWebView, jobID: String) async -> Bool {
        let jobJSON = GroupChatScripts.jsonString(jobID)
        let js = "Boolean(window.__museGroupJobs && window.__museGroupJobs[\(jobJSON)])"
        return (try? await webView.evaluateJavaScript(js)) as? Bool ?? false
    }

    private func evaluateJSON<T: Decodable>(_ webView: WKWebView, _ js: String, as type: T.Type) async -> T? {
        guard let raw = (try? await webView.evaluateJavaScript(js)) as? String,
              let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    // MARK: - State plumbing

    private func isCurrent(_ session: UUID) -> Bool {
        activeSessionID == session && !Task.isCancelled
    }

    private func update(_ accountID: UUID, session: UUID, _ mutate: (inout GroupChatParticipant) -> Void) {
        guard activeSessionID == session,
              let index = participants.firstIndex(where: { $0.accountID == accountID }) else { return }
        mutate(&participants[index])
    }

    /// False when cancelled, so callers can bail with one guard.
    private func sleep(milliseconds: Int) async -> Bool {
        do {
            try await Task.sleep(nanoseconds: UInt64(max(0, milliseconds)) * 1_000_000)
            return !Task.isCancelled
        } catch {
            return false
        }
    }

    // MARK: - History (group-chats.json, never accounts.json)

    func deleteHistory(id: UUID) {
        history.removeAll { $0.id == id }
        saveHistory()
    }

    func clearHistory() {
        history = []
        saveHistory()
    }

    private func loadHistory() {
        guard let data = try? Data(contentsOf: historyURL),
              let decoded = try? JSONDecoder().decode([GroupChatHistoryEntry].self, from: data)
        else { return }
        history = decoded
    }

    private func saveHistory() {
        guard let data = try? JSONEncoder().encode(history) else { return }
        try? data.write(to: historyURL, options: .atomic)
    }
}

// MARK: - JS result shapes (all optional: page data is never trusted)

private struct SendResult: Decodable {
    var ok: Bool?
    var status: String?
    var error: String?
}

private struct PollResult: Decodable {
    var state: String?
    var text: String?
    var transient: Bool?
    var error: String?
}

private struct WakeResult: Decodable {
    var connecting: Bool?
}

private struct DraftResult: Decodable {
    var draft: Bool?
}
