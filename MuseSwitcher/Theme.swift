import SwiftUI
import UIKit

/// Shared design language for the whole app: one place for account colors,
/// quota colors, cards, avatars and quota meters so the dashboard, the
/// account switcher and the add-account sheet all look like one app.
///
/// Surfaces always come from semantic system colors (grouped backgrounds),
/// never hardcoded white/black, so dark mode works without a second palette.
/// The only fixed colors are the hero gradient and each account's own color.
enum AppTheme {
    static let cardCornerRadius: CGFloat = 20

    /// Gradient used for the dashboard summary card and the add-account header.
    static let heroGradient = LinearGradient(
        colors: [Color.indigo, Color.blue],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    /// Quota color by how much is LEFT: comfortable, getting low, almost out.
    /// Orange instead of yellow for the middle step — yellow text and bars
    /// are hard to read on a light card.
    static func quotaColor(remainingPercent: Int) -> Color {
        if remainingPercent <= 10 { return .red }
        if remainingPercent <= 30 { return .orange }
        return .green
    }

    static func clampedPercent(_ percent: Int) -> Int {
        min(max(percent, 0), 100)
    }

    /// "5 min. ago", "2 hr. ago", "yesterday" — same style everywhere.
    static func relativeText(for date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

extension QuotaSnapshot {
    /// Percent left for display, derived from percent used when the page
    /// only reported usage. Clamped so a weird page reading can never
    /// produce a bar wider than its track.
    var displayPlanRemainingPercent: Int? {
        if let remaining = planRemainingPercent {
            return AppTheme.clampedPercent(remaining)
        }
        if let used = planUsedPercent {
            return AppTheme.clampedPercent(100 - used)
        }
        return nil
    }

    var displayExtraRemainingPercent: Int? {
        if let remaining = extraRemainingPercent {
            return AppTheme.clampedPercent(remaining)
        }
        if let used = extraUsedPercent {
            return AppTheme.clampedPercent(100 - used)
        }
        return nil
    }
}

extension Color {
    /// Hex like "#3B82F6" or "3B82F6". `brightness` below 1 darkens the
    /// color, which is how the avatar gradient gets its deep end from the
    /// single color stored on the account.
    init(hex: String, brightness: Double = 1) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let red = Double((int >> 16) & 0xFF) / 255 * brightness
        let green = Double((int >> 8) & 0xFF) / 255 * brightness
        let blue = Double(int & 0xFF) / 255 * brightness
        self.init(red: red, green: green, blue: blue)
    }
}

extension View {
    /// The standard card surface: semantic grouped background, hairline
    /// border, soft shadow. Looks right in light and dark mode.
    func appCard() -> some View {
        let shape = RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
        return self
            .background(shape.fill(Color(uiColor: .secondarySystemGroupedBackground)))
            .overlay(shape.stroke(Color.primary.opacity(0.06), lineWidth: 1))
            .shadow(color: Color.black.opacity(0.05), radius: 8, x: 0, y: 2)
    }
}

/// Round avatar with the account's initial over a gradient of its color,
/// plus a small status dot (green = session cookies saved, gray = none).
struct AccountAvatar: View {
    let account: MuseAccount
    var size: CGFloat = 52
    var showsStatus: Bool = true

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(hex: account.colorHex),
                            Color(hex: account.colorHex, brightness: 0.68)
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
        .overlay(alignment: .bottomTrailing) {
            if showsStatus {
                Circle()
                    .fill(account.isLoggedIn ? Color.green : Color(uiColor: .systemGray3))
                    .frame(width: max(size * 0.28, 9), height: max(size * 0.28, 9))
                    .overlay(
                        Circle().stroke(Color(uiColor: .secondarySystemGroupedBackground), lineWidth: 2)
                    )
            }
        }
        .accessibilityHidden(true)
    }

    private var initial: String {
        let trimmed = account.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "?" }
        return String(first).uppercased()
    }
}

/// A quota bar that fills with what is LEFT, colored by how much remains.
struct QuotaBar: View {
    let remainingPercent: Int
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.08))
                Capsule()
                    .fill(AppTheme.quotaColor(remainingPercent: remainingPercent))
                    .frame(width: geometry.size.width * fraction)
            }
        }
        .frame(height: height)
        .animation(.easeInOut(duration: 0.35), value: remainingPercent)
        .accessibilityHidden(true)
    }

    private var fraction: CGFloat {
        CGFloat(AppTheme.clampedPercent(remainingPercent)) / 100
    }
}

/// One quota line, readable at a glance: label and "% left" on top, the bar
/// under it, then the page's own value and reset/subtext as a caption.
///
/// When the page gave no percentage at all, the bar is dropped and the raw
/// value takes the "% left" spot instead of inventing a number.
struct QuotaMeter: View {
    let label: String
    let value: String
    let subtext: String?
    let remainingPercent: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                if let remaining = remainingPercent {
                    Text("\(remaining)% left")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.quotaColor(remainingPercent: remaining))
                        .monospacedDigit()
                } else if !value.isEmpty {
                    Text(value)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.trailing)
                }
            }
            if let remaining = remainingPercent {
                QuotaBar(remainingPercent: remaining)
            }
            if let detail = detailText {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// The page's own words under the bar: its value (unless that value is
    /// already shown in place of a missing percentage) and its subtext,
    /// e.g. a reset time.
    private var detailText: String? {
        var parts: [String] = []
        let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if remainingPercent != nil, !trimmedValue.isEmpty {
            parts.append(trimmedValue)
        }
        if let subtext = subtext {
            let trimmedSubtext = subtext.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedSubtext.isEmpty {
                parts.append(trimmedSubtext)
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Compact quota readout for list rows (the account switcher): percent left
/// over a short bar, or a quiet placeholder when nothing was checked yet.
struct QuotaMiniReadout: View {
    let snapshot: QuotaSnapshot?

    var body: some View {
        if let snapshot = snapshot {
            if let remaining = snapshot.displayPlanRemainingPercent {
                VStack(alignment: .trailing, spacing: 4) {
                    Text("\(remaining)% left")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.quotaColor(remainingPercent: remaining))
                        .monospacedDigit()
                    QuotaBar(remainingPercent: remaining, height: 5)
                        .frame(width: 64)
                }
            } else {
                Text(snapshot.planValue)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
        } else {
            Text("No quota yet")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
