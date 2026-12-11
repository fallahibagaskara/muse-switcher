import SwiftUI
import UIKit
import WebKit

/// Shared pieces of the group chat screens: the hidden-but-mounted web view
/// host, the status pill and the avatar for people who are no longer in the
/// account store. The list, the editor and the thread all draw from here so
/// a status or a missing member never looks like two different things.

// MARK: - Web view host

/// Keeps the participants' web views in the hierarchy at real size, behind
/// the opaque UI. See the GroupChatsView header for why this exists and
/// why the container — never the web views — is what refuses touches.
///
/// Moved here unchanged from the first group chats screen (only the access
/// level changed: the list screen mounts it now, and the container type
/// has to be as visible as the representable that returns it). The rules
/// it enforces still hold wherever it is mounted: full size, not hidden,
/// no alpha or interaction flags touched on the web views themselves, so
/// each page comes back to its account screen exactly as it left it.
struct GroupWebViewHost: UIViewRepresentable {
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

final class GroupWebViewContainer: UIView {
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

// MARK: - Status pill

/// One message status, same capsule everywhere. Color carries the meaning
/// at a glance: blue while something is actually happening, gray while it
/// is only waiting its turn, green done, orange needs the user (sign in
/// again, or it took too long), red failed, gray cancelled.
///
/// Queued is deliberately NOT blue. With only a few accounts running at
/// once, a queued member is doing nothing yet, and a screen of blue pills
/// would claim otherwise.
struct GroupStatusPill: View {
    let status: GroupChatStatus

    var body: some View {
        Text(status.label)
            .font(.caption2.weight(.bold))
            .foregroundStyle(color)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(color.opacity(0.13)))
            .fixedSize()
            .accessibilityLabel("Status: \(status.label)")
    }

    private var color: Color {
        switch status {
        case .queued: return Color(uiColor: .systemGray)
        case .preparing, .sending, .waiting: return .blue
        case .done: return .green
        case .needsLogin, .timedOut: return .orange
        case .failed: return .red
        case .cancelled: return .secondary
        }
    }
}

// MARK: - Snapshot avatar

/// Avatar for a sender we only have a snapshot of — the account was
/// deleted, or the group is an archived history entry whose members may
/// not exist any more. Same gradient and initial as `AccountAvatar`, minus
/// the sign-in dot: there is no live session to report on, and a gray dot
/// would pretend we checked.
struct SnapshotAvatar: View {
    let name: String
    let colorHex: String?
    var size: CGFloat = 36

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(hex: usableHex),
                            Color(hex: usableHex, brightness: 0.68)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Text(initial)
                .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// `Color(hex:)` turns anything it cannot parse into black, so a
    /// missing or malformed snapshot color falls back to system gray
    /// instead of a black hole in the feed.
    private var usableHex: String {
        guard let colorHex else { return "#8E8E93" }
        let cleaned = colorHex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        let isHex = cleaned.count == 6 && cleaned.allSatisfy { $0.isHexDigit }
        return isHex ? colorHex : "#8E8E93"
    }

    private var initial: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "?" }
        return String(first).uppercased()
    }
}
