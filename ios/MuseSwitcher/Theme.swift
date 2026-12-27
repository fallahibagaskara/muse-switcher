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
        formatter.locale = Locale(identifier: UserDefaults.standard.string(forKey: "appLanguage") == "id" ? "id" : "en")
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
    /// White track/bar for the colored big account card, where the
    /// semantic colors would wash out.
    var onDark: Bool = false

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(onDark ? Color.white.opacity(0.3) : Color.primary.opacity(0.08))
                Capsule()
                    .fill(onDark ? Color.white : AppTheme.quotaColor(remainingPercent: remainingPercent))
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
    @AppStorage("appLanguage") private var appLanguage = "en"
    let label: String
    let value: String
    let subtext: String?
    let remainingPercent: Int?
    var onDark: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(L(label))
                    .lineLimit(1)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(onDark ? Color.white : Color.primary)
                Spacer(minLength: 8)
                if let remaining = remainingPercent {
                    Text(String(format: L("%@%% left"), "\(remaining)"))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(onDark ? Color.white : AppTheme.quotaColor(remainingPercent: remaining))
                        .monospacedDigit()
                } else if !value.isEmpty {
                    Text(value)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(onDark ? Color.white : Color.primary)
                        .multilineTextAlignment(.trailing)
                }
            }
            // Bar and detail line are always present (empty track
            // / blank caption when unknown) so a meter is exactly
            // as tall before its info loads as after.
            QuotaBar(remainingPercent: remainingPercent ?? 0, onDark: onDark)
            Text(detailText ?? " ")
                .font(.caption)
                .lineLimit(1)
                .foregroundStyle(onDark ? Color.white.opacity(0.85) : Color.secondary)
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
    @AppStorage("appLanguage") private var appLanguage = "en"
    let snapshot: QuotaSnapshot?

    var body: some View {
        if let snapshot = snapshot {
            if let remaining = snapshot.displayPlanRemainingPercent {
                VStack(alignment: .trailing, spacing: 4) {
                    Text(String(format: L("%@%% left"), "\(remaining)"))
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
            Text(L("No quota yet"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Language (English / Bahasa Indonesia)

/// App language, stored in UserDefaults under "appLanguage"
/// ("en" default, or "id"). Views read it through
/// `@AppStorage("appLanguage")` so changing it re-renders them
/// right away; `L(_:)` below reads the same key for the lookup.
/// Only this app's own UI text goes through `L(_:)` — approval /
/// quota matching against muse.ai page text is untouched.
enum AppLanguage: String, CaseIterable {
    case en
    case id

    var displayName: String {
        switch self {
        case .en: return "English"
        case .id: return "Bahasa Indonesia"
        }
    }
}

/// App appearance, stored in UserDefaults under "appAppearance"
/// ("system" default, "light", or "dark"). ContentView applies it
/// with `preferredColorScheme`, so picking one in Pengaturan takes
/// effect immediately on every tab and sheet; "system" passes nil
/// and follows the iPhone's own setting.
enum AppAppearance: String, CaseIterable {
    case system
    case light
    case dark

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var label: String {
        switch self {
        case .system: return L("System")
        case .light: return L("Light")
        case .dark: return L("Dark")
        }
    }
}

/// Localizes one hardcoded English UI string. English (and any
/// string missing from the Indonesian dictionary) falls back to
/// the string itself, so untranslated text still shows in English
/// instead of breaking. Format strings keep their `%@`
/// placeholders in both languages and are filled by the caller
/// with `String(format:)`.
func L(_ en: String) -> String {
    guard UserDefaults.standard.string(forKey: "appLanguage") == AppLanguage.id.rawValue else {
        return en
    }
    return AppLocalization.indonesian[en] ?? en
}

enum AppLocalization {
    static let indonesian: [String: String] = [
        "Search messages": "Cari pesan",
        "Muse Switcher is now SwitchShelf": "Muse Switcher sekarang jadi SwitchShelf",
        "This is the final Muse Switcher release. Development continues in SwitchShelf by Fallahi Bagaskara — macOS, Windows, Linux, iOS and Android, with per-account proxy for AI, social and Google accounts. Export a backup here (Settings, Backup, Export) and import it in SwitchShelf; all accounts come with you.": "Ini rilis terakhir Muse Switcher. Pengembangan berlanjut di SwitchShelf oleh Fallahi Bagaskara — macOS, Windows, Linux, iOS dan Android, dengan proxy per akun untuk akun AI, sosial dan Google. Export backup di sini (Pengaturan, Backup, Export) lalu impor di SwitchShelf; semua akun ikut pindah.",
        "Opens the SwitchShelf download page in Safari": "Membuka halaman download SwitchShelf di Safari",
        "Health check": "Cek kesehatan",
        "Could not return to this group's dedicated side chat, so nothing was sent — sending would have landed in the main chat. Open the account, warm up the page, then try again.": "Tidak bisa kembali ke side chat khusus grup ini, jadi tidak ada yang terkirim — kalau dikirim akan masuk ke chat utama. Buka akunnya, panaskan halamannya, lalu coba lagi.",
        "The dedicated side chat could not be confirmed (the page may still be loading), so nothing was sent — sending would have landed in the main chat. Open the account, warm up the page, then try again.": "Side chat khusus belum bisa dipastikan (halaman mungkin masih loading), jadi tidak ada yang terkirim — kalau dikirim akan masuk ke chat utama. Buka akunnya, panaskan halamannya, lalu coba lagi.",
        "Dedicated side-chat isolation could not be confirmed, so nothing was sent — sending would have landed in the main chat. Open the account, warm up the page, then try again.": "Isolasi side chat khusus belum bisa dipastikan, jadi tidak ada yang terkirim — kalau dikirim akan masuk ke chat utama. Buka akunnya, panaskan halamannya, lalu coba lagi.",
        "This account's sign-in has expired. Open the account and sign in again, then try again.": "Login akun ini sudah kedaluwarsa. Buka akunnya dan login lagi, lalu coba lagi.",
        "Quota stale": "Kuota basi",
        "Quota fresh": "Kuota segar",
        "Direct (no proxy)": "Langsung (tanpa proxy)",
        "Auto-approve": "Auto-approve",
        "No accounts yet": "Belum ada akun",
        "Warning: this file contains full login sessions — anyone who gets it can open your accounts. Prefer the encrypted backup above. Proxy settings and passwords are not included.": "Peringatan: file ini berisi sesi login penuh — siapa pun yang mendapatkannya bisa membuka akunmu. Utamakan backup terenkripsi di atas. Pengaturan proxy dan password tidak termasuk.",
        "Compare view": "Tampilan banding",
        "List view": "Tampilan daftar",
        "Export as Markdown": "Ekspor sebagai Markdown",
        "Export failed": "Ekspor gagal",
        "Adopt": "Adopsi",
        "Adopted": "Teradopsi",
        "Adopted baseline": "Baseline teradopsi",
        "Share this proxy with another account?": "Bagikan proxy ini dengan akun lain?",
        "Share anyway": "Tetap bagikan",
        "Account(s) %@ already use this proxy. Sharing one exit IP can link the accounts.": "Akun %@ sudah memakai proxy ini. Berbagi satu IP keluar bisa mengaitkan akun-akun itu.",
        "Commander": "Komandan",
        "Stopped": "Dihentikan",
        "Quote": "Kutip",
        "Replying to": "Membalas",
        "Replying to %@": "Membalas %@",
        "Clear quote": "Hapus kutipan",
        "Photo": "Foto",
        "%@ photo(s)": "%@ foto",
        "%@ photo(s) attached": "%@ foto terlampir",
        "1 round": "1 ronde",
        "%@ rounds": "%@ ronde",
        "Members reply to each other each extra round — quota multiplies.": "Anggota saling membalas tiap ronde ekstra — kuota berlipat.",
        "Share latest round as PNG": "Bagikan ronde terakhir sebagai PNG",
        "Share all as long PNG": "Bagikan semua sebagai PNG panjang",
        "Apply scenario template": "Terapkan template skenario",
        "Template applied: %@": "Template diterapkan: %@",
        "A template sets Commander mode, member roles in order, and shared context. Apply it in the thread after saving if you want roles written immediately.": "Template mengatur mode Komandan, peran anggota sesuai urutan, dan konteks bersama. Terapkan di thread setelah menyimpan kalau peran mau langsung tertulis.",
        "First target is commander: it assigns sub-tasks, the rest execute in parallel, then the commander synthesizes. Member order matters.": "Target pertama jadi komandan: membagi sub-tugas, sisanya eksekusi paralel, lalu komandan menyusun kesimpulan. Urutan anggota penting.",
        "First member commands: assigns sub-tasks, others execute in parallel, commander synthesizes.": "Anggota pertama memimpin: membagi sub-tugas, yang lain eksekusi paralel, komandan menyusun kesimpulan.",
        "Commander needs at least two members — the first commands, the rest execute.": "Komandan butuh minimal dua anggota — yang pertama memimpin, sisanya eksekusi.",
        "Commander dispatch": "Pembagian tugas komandan",
        "Commander task": "Tugas dari komandan",
        "Commander synthesis": "Kesimpulan komandan",
        "Diagram": "Diagram",
        "Source": "Sumber",
        "Share failed": "Gagal membagikan",
        "Usage, last 24 hours": "Penggunaan 24 jam terakhir",
        "+%@%% plan quota": "+%@%% kuota paket",
        "Observed from plan-quota increases between readings on this iPhone. A reset or a missed reading is never counted as usage.": "Dari kenaikan kuota paket antar pembacaan di iPhone ini. Reset atau pembacaan yang terlewat tidak pernah dihitung sebagai penggunaan.",
        "Scheduled tasks": "Tugas terjadwal",
        "None detected yet. Open an account — tasks the page itself loads are listed here, per account.": "Belum terdeteksi. Buka akun — tugas yang dimuat halaman itu sendiri akan terdaftar di sini, per akun.",
        "Cancel": "Batal",
        "Done": "Selesai",
        "Save": "Simpan",
        "Edit": "Ubah",
        "Close": "Tutup",
        "Open": "Buka",
        "Later": "Nanti",
        "Update": "Perbarui",
        "Share": "Bagikan",
        "Dismiss": "Tutup",
        "Create": "Buat",
        "Select": "Pilih",
        "Rename": "Ganti nama",
        "Remove": "Hapus",
        "Copy": "Salin",
        "Copied": "Tersalin",
        "Retry": "Coba lagi",
        "Stop": "Berhenti",
        "Name": "Nama",
        "Account": "Akun",
        "Accounts": "Akun",
        "Dashboard": "Dashboard",
        "Language": "Bahasa",
        "Type": "Tipe",
        "Enabled": "Aktif",
        "Description": "Deskripsi",
        "Instructions": "Instruksi",
        "Members": "Anggota",
        "Archive": "Arsip",
        "Running": "Berjalan",
        "Selected": "Dipilih",
        "Status": "Status",
        "Proxy": "Proxy",
        "Not selected": "Tidak dipilih",
        "Member": "Anggota",
        "Full": "Penuh",
        "Filtered": "Tersaring",
        "Additional tokens": "Token tambahan",
        "No quota yet": "Kuota belum dicek",
        "Quota not checked yet": "Kuota belum dicek",
        "Quota": "Kuota",
        "Logged in": "Sudah login",
        "Not logged in": "Belum login",
        "Sign in": "Masuk",
        "Current account": "Akun saat ini",
        "Opening account…": "Membuka akun…",
        "This account no longer exists.": "Akun ini sudah tidak ada.",
        "Back to dashboard": "Kembali ke dashboard",
        "All accounts and quota": "Semua akun dan kuota",
        "Switch account": "Ganti akun",
        "Next account": "Akun berikutnya",
        "Previous account": "Akun sebelumnya",
        "Swipe up or down to change account": "Geser ke atas atau bawah untuk ganti akun",
        "Reload": "Muat ulang",
        "Reload page": "Muat ulang halaman",
        "Refresh quota": "Perbarui kuota",
        "More actions": "Aksi lainnya",
        "☀️ Keep-awake on — screen stays on for auto-approve": "☀️ Layar tetap menyala — untuk auto-approve",
        "Keep-awake on, screen stays on for auto-approve": "Layar tetap menyala untuk auto-approve",
        "Add account": "Tambah akun",
        "Import backup": "Impor backup",
        "Delete account?": "Hapus akun?",
        "The account, its saved session cookies and its quota are removed from this iPhone. This cannot be undone.": "Akun, cookies sesi tersimpan, dan kuotanya dihapus dari iPhone ini. Ini tidak bisa dibatalkan.",
        "Filtered — danger cards stay manual": "Tersaring — kartu berbahaya tetap manual",
        "Full — allow everything": "Penuh — izinkan semuanya",
        "Filtered: one-time tool “Allow” buttons for this account are clicked automatically, including publish/post/upload/schedule content. Payment/purchase, sending email or messages to people, cards whose main purpose is deleting, password/credential/security changes, “Always allow”, and anything ambiguous stay manual.\n\nFull: EVERY standard one-time “Allow”/“Approve” card is clicked automatically, whatever the task — including payment, deleting and password cards. Only “Always allow” (permanent permission) is never clicked. Full is dangerous: only choose it for an account where that is really what you want. Detection is text-based and cannot be perfect in either mode.": "Tersaring: tombol “Allow” sekali pakai untuk akun ini diklik otomatis, termasuk publish/post/upload/jadwalkan konten. Pembayaran/pembelian, kirim email atau pesan ke orang, kartu yang tujuan utamanya menghapus, perubahan password/kredensial/keamanan, “Always allow”, dan apa pun yang ambigu tetap manual.\n\nPenuh: SEMUA kartu “Allow”/“Approve” sekali pakai standar diklik otomatis, apa pun tugasnya — termasuk pembayaran, hapus, dan password. Hanya “Always allow” (izin permanen) yang tidak pernah diklik. Mode Penuh berbahaya: pilih hanya untuk akun yang memang kamu mau begitu. Deteksinya berbasis teks dan tidak bisa sempurna di mode mana pun.",
        "Hides this update until a newer version is released": "Sembunyikan update ini sampai versi lebih baru dirilis",
        "Most quota left": "Kuota tersisa terbanyak",
        "Open an account and its quota will show up here.": "Buka satu akun dan kuotanya akan muncul di sini.",
        "Refresh quota for open accounts": "Perbarui kuota akun yang terbuka",
        "Group Chats": "Chat Grup",
        "Your groups, with @mentions, roles, review and A2A relay.": "Grup kamu, dengan @mention, peran, review, dan relay A2A.",
        "Open your group chats": "Buka chat grup kamu",
        "Manage": "Kelola",
        "Manage accounts: reorder, rename or delete": "Kelola akun: urutkan, ganti nama, atau hapus",
        "Search accounts by name or email": "Cari akun berdasarkan nama atau email",
        "Clear search": "Hapus pencarian",
        "Show all accounts": "Tampilkan semua akun",
        "Open account": "Buka akun",
        "Dedicated proxy…": "Proxy khusus…",
        "Reorder accounts": "Urutkan akun",
        "Change auto-approve mode…": "Ganti mode auto-approve…",
        "Turn on auto-approve…": "Nyalakan auto-approve…",
        "Delete account": "Hapus akun",
        "Open to check quota": "Buka untuk cek kuota",
        "Opens this account": "Membuka akun ini",
        "Dedicated proxy": "Proxy khusus",
        "Proxy off": "Proxy mati",
        "Proxy configured but off": "Proxy diatur tapi mati",
        "No accounts yet": "Belum ada akun",
        "Add your first Muse account and switch between accounts without logging in again. Each one keeps its own isolated session, with the real desktop muse.ai.": "Tambahkan akun Muse pertamamu dan berpindah antar akun tanpa login lagi. Setiap akun punya sesi terpisah sendiri, dengan muse.ai desktop asli.",
        "Import a backup instead": "Impor backup saja",
        "Auto-approve": "Auto-approve",
        "Off by default, per account (long-press an account card): Filtered clicks one-time “Allow” buttons but keeps payment, sending email/messages to people, delete-purpose, password/security and “Always allow” cards manual — publish/post/upload/schedule content is allowed. Full clicks every standard one-time “Allow”/“Approve” card whatever the task, payment/delete/password included; only “Always allow” is never clicked. While the app is in front, up to 4 auto-approve accounts are watched in hidden pages (rotating every 60 seconds when more are on), so you do not need to open each chat. The setting is local to this iPhone and is not included in cookie backups.": "Mati secara default, per akun (tekan lama kartu akun): mode Tersaring mengklik tombol “Allow” sekali pakai tapi pembayaran, kirim email/pesan ke orang, kartu hapus, password/keamanan, dan “Always allow” tetap manual — publish/post/upload/jadwalkan konten diizinkan. Mode Penuh mengklik semua kartu “Allow”/“Approve” sekali pakai standar apa pun tugasnya, termasuk pembayaran/hapus/password; hanya “Always allow” yang tidak pernah diklik. Selama app di depan, sampai 4 akun auto-approve dipantau di halaman tersembunyi (bergantian tiap 60 detik kalau yang menyala lebih banyak), jadi kamu tidak perlu membuka tiap chat. Pengaturan ini lokal di iPhone ini dan tidak ikut backup cookies.",
        "Keep screen awake for auto-approve": "Layar tetap menyala untuk auto-approve",
        "iOS cannot run auto-approve in the background. With this on, the screen will not dim or lock while Muse Switcher is in front, so approvals keep being clicked while you are away. You can leave the app on the dashboard — auto-approve accounts are watched in hidden pages. Uses more battery.": "iOS tidak bisa menjalankan auto-approve di latar belakang. Dengan ini menyala, layar tidak akan redup atau terkunci selama Muse Switcher di depan, jadi approval tetap diklik saat kamu pergi. Kamu bisa meninggalkan app di dashboard — akun auto-approve dipantau di halaman tersembunyi. Memakai baterai lebih banyak.",
        "No account has auto-approve on yet — long-press an account card to turn it on.": "Belum ada akun dengan auto-approve menyala — tekan lama kartu akun untuk menyalakannya.",
        "No auto-approvals logged yet.": "Belum ada auto-approve yang tercatat.",
        "Updates": "Pembaruan",
        "Check for updates": "Cek pembaruan",
        "Checking for updates…": "Mengecek pembaruan…",
        "Checks GitHub for a newer Muse Switcher release now": "Cek GitHub sekarang untuk rilis Muse Switcher yang lebih baru",
        "Backup": "Backup",
        "Export all cookies": "Ekspor semua cookies",
        "Plain cookies backup (JSON)": "Backup cookies biasa (JSON)",
        "Same format as the Mac app": "Format sama seperti app Mac",
        "The backup file is unprotected — treat it like a password. It uses the same format as the Mac app, so you can move accounts between devices. Proxy settings and passwords are not included.": "File backup tidak terproteksi — perlakukan seperti password. Formatnya sama seperti app Mac, jadi akun bisa dipindah antar perangkat. Pengaturan dan password proxy tidak ikut.",
        "Could not write the backup file.": "Tidak bisa menulis file backup.",
        "Could not access the selected file.": "Tidak bisa mengakses file yang dipilih.",
        "Could not read the selected file.": "Tidak bisa membaca file yang dipilih.",
        "This file does not look like a Muse Switcher backup.": "File ini tidak terlihat seperti backup Muse Switcher.",
        "Couldn't check for updates. Check your connection and try again.": "Tidak bisa mengecek pembaruan. Cek koneksimu dan coba lagi.",
        "Choose the language for this app. It applies right away and is saved on this iPhone.": "Pilih bahasa untuk app ini. Langsung berlaku dan tersimpan di iPhone ini.",
        "Select accounts": "Pilih akun",
        "Manage accounts": "Kelola akun",
        "Select All": "Pilih Semua",
        "Deselect All": "Batalkan Pilihan",
        "Stops reordering": "Berhenti mengurutkan",
        "Shows drag handles to reorder accounts": "Tampilkan pegangan seret untuk mengurutkan akun",
        "Select several accounts to delete at once": "Pilih beberapa akun untuk dihapus sekaligus",
        "Tap accounts to select them, then Delete. Select All picks every account in this list.": "Ketuk akun untuk memilihnya, lalu Hapus. Pilih Semua memilih semua akun di daftar ini.",
        "Tap Edit, then drag the handles to change the order accounts appear in on the dashboard and in the switcher. Tap Select to delete several accounts at once.": "Ketuk Ubah, lalu seret pegangannya untuk mengubah urutan akun di dashboard dan di switcher. Ketuk Pilih untuk menghapus beberapa akun sekaligus.",
        "No accounts": "Tidak ada akun",
        "There are no accounts on this iPhone. Tap Done and add one from the dashboard.": "Tidak ada akun di iPhone ini. Ketuk Selesai dan tambahkan dari dashboard.",
        "Tap to deselect": "Ketuk untuk batal memilih",
        "Tap to select for deletion": "Ketuk untuk memilih untuk dihapus",
        "None selected": "Tidak ada yang dipilih",
        "Delete, nothing selected": "Hapus, tidak ada yang dipilih",
        "Delete 1 account?": "Hapus 1 akun?",
        "Delete 1 account": "Hapus 1 akun",
        "Account name": "Nama akun",
        "Rename account": "Ganti nama akun",
        "Only the name shown in this app changes. The Muse account itself is untouched.": "Hanya nama yang tampil di app ini yang berubah. Akun Muse-nya sendiri tidak disentuh.",
        "Use a dedicated proxy for this account": "Pakai proxy khusus untuk akun ini",
        "Only this account's traffic uses it — sign-in, chats, quota and group chats included. Other accounts keep their own connection. If the proxy is down, this account will not load instead of silently using your real IP.": "Hanya trafik akun ini yang memakainya — termasuk masuk, chat, kuota, dan chat grup. Akun lain tetap dengan koneksinya sendiri. Kalau proxy mati, akun ini tidak akan termuat, bukan diam-diam memakai IP aslimu.",
        "Host (gate.example.com)": "Host (gate.example.com)",
        "Port (8080)": "Port (8080)",
        "Username (optional)": "Username (opsional)",
        "Password (saved — leave blank to keep)": "Password (tersimpan — kosongkan untuk tetap pakai)",
        "Password (optional)": "Password (opsional)",
        "Leave username and password empty if your provider whitelists your IP instead. The password is stored in this iPhone's Keychain only — never in the cookie backup.": "Kosongkan username dan password kalau providermu memakai whitelist IP. Password disimpan hanya di Keychain iPhone ini — tidak pernah di backup cookies.",
        "Fill the fields from this": "Isi kolom dari teks ini",
        "How do I get a proxy?": "Bagaimana cara dapat proxy?",
        "Paste what your provider gave you": "Tempel yang diberikan providermu",
        "Also accepts host:port:user:pass. Filling only puts the values in the fields above — check them, test, then Save.": "Juga menerima host:port:user:pass. Mengisi hanya memasukkan nilai ke kolom di atas — cek, tes, lalu Simpan.",
        "Testing…": "Mengetes…",
        "Test connection": "Tes koneksi",
        "Saving reloads this account's page next time you open it, so the new route applies to everything. The login itself is kept.": "Menyimpan akan memuat ulang halaman akun ini saat berikutnya dibuka, supaya rute baru berlaku untuk semuanya. Loginnya sendiri tetap tersimpan.",
        "Remove proxy from this account": "Hapus proxy dari akun ini",
        "Remove this account's proxy?": "Hapus proxy akun ini?",
        "Remove proxy": "Hapus proxy",
        "The saved password is deleted too, and the account goes back to your normal connection.": "Password tersimpan juga dihapus, dan akun kembali ke koneksi biasamu.",
        "Enter the proxy host — the address your provider gave you, like gate.example.com or 203.0.113.10.": "Masukkan host proxy — alamat dari providermu, seperti gate.example.com atau 203.0.113.10.",
        "The port must be a number between 1 and 65535, like 8080 or 1080.": "Port harus angka antara 1 dan 65535, seperti 8080 atau 1080.",
        "The username cannot contain spaces. Copy it exactly as your provider gave it.": "Username tidak boleh mengandung spasi. Salin persis seperti dari providermu.",
        "You typed a password but no username. Fill in both, or clear both if your provider whitelists your IP.": "Kamu mengisi password tapi tanpa username. Isi keduanya, atau kosongkan keduanya kalau providermu memakai whitelist IP.",
        "You typed a username but no password. Fill in both, or clear both if your provider whitelists your IP.": "Kamu mengisi username tapi tanpa password. Isi keduanya, atau kosongkan keduanya kalau providermu memakai whitelist IP.",
        "The password could not be saved to the Keychain, so nothing was changed. Unlock the iPhone and try again.": "Password tidak bisa disimpan ke Keychain, jadi tidak ada yang berubah. Buka kunci iPhone dan coba lagi.",
        "The proxy could not be removed. Try again.": "Proxy tidak bisa dihapus. Coba lagi.",
        "That does not look like a proxy address. Use protocol://user:pass@host:port (protocol is http or socks5) or host:port:user:pass — the tutorial shows examples.": "Itu tidak terlihat seperti alamat proxy. Pakai protocol://user:pass@host:port (protocol http atau socks5) atau host:port:user:pass — tutorialnya menunjukkan contoh.",
        "Filled in. Test the connection, then Save.": "Sudah terisi. Tes koneksinya, lalu Simpan.",
        "Method": "Cara",
        "Login in app": "Login di app",
        "Import cookies": "Impor cookies",
        "How to add this account": "Cara menambahkan akun ini",
        "Email (optional)": "Email (opsional)",
        "The name is only a label in this app, so make it easy to tell apart — for example the account's purpose.": "Nama hanya label di app ini, jadi buat yang gampang dibedakan — misalnya tujuan akunnya.",
        "Could not add account": "Tidak bisa menambahkan akun",
        "Add a Muse account": "Tambah akun Muse",
        "Its own isolated session, switchable any time without logging in again.": "Sesinya terpisah sendiri, bisa diganti kapan saja tanpa login lagi.",
        "After creating the account, muse.ai opens in its own isolated view. Sign in once — your session is saved automatically.": "Setelah akun dibuat, muse.ai terbuka di tampilannya sendiri yang terpisah. Masuk sekali — sesimu tersimpan otomatis.",
        "Create account": "Buat akun",
        "How do I get my cookies?": "Bagaimana cara dapat cookies saya?",
        "Step by step, in plain words — from Muse Switcher on your Mac or from your browser. Ada ringkasan Bahasa Indonesia juga.": "Langkah demi langkah, dengan kata sederhana — dari Muse Switcher di Mac kamu atau dari browser.",
        "Opens a step-by-step cookie tutorial": "Membuka tutorial cookies langkah demi langkah",
        "Pasted cookies": "Cookies yang ditempel",
        "Paste cookies": "Tempel cookies",
        "Accepts a JSON array, Netscape cookies.txt, or a raw name=value; header. Get them from the Cookie Editor browser extension on your Mac.": "Menerima array JSON, Netscape cookies.txt, atau header name=value; mentah. Ambil dari ekstensi browser Cookie Editor di Mac kamu.",
        "Choose a file…": "Pilih file…",
        "A full Muse Switcher backup file works here too — every account in it is added, duplicates skipped.": "File backup Muse Switcher lengkap juga bisa di sini — semua akun di dalamnya ditambahkan, yang duplikat dilewati.",
        "Dedicated proxy address, optional": "Alamat proxy khusus, opsional",
        "Dedicated proxy (optional)": "Proxy khusus (opsional)",
        "Leave empty for your normal connection. Accepts http:// or socks5:// with user:pass@host:port, or host:port:user:pass. It applies to the account created here; a multi-account backup file keeps each account proxy-free, set them afterwards from the account card. Never use a free proxy for a logged-in account.": "Kosongkan untuk koneksi biasamu. Menerima http:// atau socks5:// dengan user:pass@host:port, atau host:port:user:pass. Ini berlaku untuk akun yang dibuat di sini; file backup banyak akun tetap tanpa proxy untuk tiap akun, atur setelahnya dari kartu akun. Jangan pernah pakai proxy gratis untuk akun yang sudah login.",
        "That proxy address does not look right. Use protocol://user:pass@host:port (protocol is http or socks5) or host:port:user:pass — or clear the field to use your normal connection.": "Alamat proxy itu terlihat tidak benar. Pakai protocol://user:pass@host:port (protocol http atau socks5) atau host:port:user:pass — atau kosongkan kolomnya untuk memakai koneksi biasamu.",
        "No cookies found. Paste a JSON array, Netscape cookies.txt, or a raw Cookie header.": "Tidak ada cookies ditemukan. Tempel array JSON, Netscape cookies.txt, atau header Cookie mentah.",
        "No cookies found in this file.": "Tidak ada cookies ditemukan di file ini.",
        "This group is gone": "Grup ini sudah tidak ada",
        "It was deleted, so there is no thread to show.": "Grupnya sudah dihapus, jadi tidak ada thread untuk ditampilkan.",
        "Delete this group?": "Hapus grup ini?",
        "Start a new topic?": "Mulai topik baru?",
        "Keep shared context": "Pertahankan konteks bersama",
        "Clear shared context too": "Hapus konteks bersama juga",
        "The group and its whole message history, shared context and skills are removed from this iPhone. The accounts themselves are untouched. This cannot be undone.": "Grup dan seluruh riwayat pesannya, konteks bersama, dan skill dihapus dari iPhone ini. Akunnya sendiri tidak disentuh. Ini tidak bisa dibatalkan.",
        "Kept from the old one-prompt group chats. Read-only — open one to reread it, or delete it from its menu.": "Disimpan dari chat grup satu-prompt lama. Hanya-baca — buka untuk membaca ulang, atau hapus dari menunya.",
        "New group": "Grup baru",
        "A round is running — keep this screen open. You can read any group meanwhile, but sending waits until it finishes.": "Satu ronde sedang berjalan — biarkan layar ini terbuka. Kamu bisa membaca grup mana pun sementara itu, tapi mengirim menunggu sampai selesai.",
        "Several accounts, one room": "Beberapa akun, satu ruangan",
        "A group keeps its members, its history and what they share: background context, a role for each member, and skills. Ask everyone at once, let one draft and the others review, or let members hand off to each other — the same collaboration modes as the Mac app.": "Grup menyimpan anggotanya, riwayatnya, dan yang mereka bagi: konteks latar, peran untuk tiap anggota, dan skill. Tanya semua sekaligus, biarkan satu membuat draf dan yang lain me-review, atau biarkan anggota saling serah-terima — mode kolaborasi yang sama seperti app Mac.",
        "Add an account first": "Tambahkan akun dulu",
        "A group is made of your Muse accounts, and there are none on this iPhone yet. Add one or two on the dashboard, then come back.": "Grup terdiri dari akun Muse kamu, dan belum ada satu pun di iPhone ini. Tambahkan satu atau dua di dashboard, lalu kembali.",
        "Create your first group": "Buat grup pertamamu",
        "Prompts go into each account's chat that is already open, like the Mac app — a group does not start new muse.ai chats. An account sitting on Spaces or settings is taken to muse.ai home first.": "Prompt masuk ke chat tiap akun yang sudah terbuka, seperti app Mac — grup tidak memulai chat muse.ai baru. Akun yang sedang di Spaces atau pengaturan dibawa ke beranda muse.ai dulu.",
        "An account with an unsent draft in its chat box is skipped, never overwritten.": "Akun dengan draf belum terkirim di kotak chatnya dilewati, tidak pernah ditimpa.",
        "No member limit, but accounts run in waves so the phone is never holding every desktop page at once — big groups simply take longer. Keep this screen open while a round runs; iOS can still reclaim a page under memory pressure, and that member will say so instead of hanging.": "Tidak ada batas anggota, tapi akun berjalan bergelombang supaya HP tidak menampung semua halaman desktop sekaligus — grup besar hanya butuh waktu lebih lama. Biarkan layar ini terbuka selama ronde berjalan; iOS masih bisa mengambil kembali halaman saat memori tertekan, dan anggota itu akan mengatakannya, bukan menggantung.",
        "Every account spends its own quota, and review chains and handoffs spend it more than once.": "Setiap akun memakai kuotanya sendiri, dan rantai review serta serah-terima memakainya lebih dari sekali.",
        "Archive · read-only": "Arsip · hanya-baca",
        "Readable now; sending waits for the running round.": "Bisa dibaca sekarang; mengirim menunggu ronde yang berjalan.",
        "No members left — edit to add accounts": "Tidak ada anggota tersisa — ubah untuk menambah akun",
        "Delete group…": "Hapus grup…",
        "Edit group": "Ubah grup",
        "Knowledge & skills": "Pengetahuan & skill",
        "New topic…": "Topik baru…",
        "e.g. Code review board": "mis. Dewan review kode",
        "Pick at least one": "Pilih minimal satu",
        "No upper limit — but every member is a full desktop muse.ai, run in waves, so a big group takes a while and every account spends its own quota. Two to five is the sweet spot on a phone.": "Tidak ada batas atas — tapi setiap anggota adalah muse.ai desktop penuh, berjalan bergelombang, jadi grup besar butuh waktu dan setiap akun memakai kuotanya sendiri. Dua sampai lima paling pas di HP.",
        "Not logged in yet — it will be skipped until it is": "Belum login — akan dilewati sampai sudah login",
        "Speaking order": "Urutan bicara",
        "drafts": "membuat draf",
        "finalises": "memfinalkan",
        "reviews": "me-review",
        "Review flow is defined by this order: the first member drafts, the middle members cross-review, the last one finalises.": "Alur review ditentukan urutan ini: anggota pertama membuat draf, anggota tengah saling me-review, yang terakhir memfinalkan.",
        "Answers are shown in this order, and it is the order waves start in.": "Jawaban ditampilkan dalam urutan ini, dan ini urutan gelombang dimulai.",
        "Collaboration mode": "Mode kolaborasi",
        "Handoff limit": "Batas serah-terima",
        "How many times a reply may hand off to another member before the round stops on its own. Each hop is another full answer, on that account's quota.": "Berapa kali balasan boleh serah-terima ke anggota lain sebelum ronde berhenti sendiri. Setiap lompatan adalah jawaban penuh lain, memakai kuota akun itu.",
        "Pick at least two members for a real draft-and-review chain.": "Pilih minimal dua anggota untuk rantai draf-dan-review yang nyata.",
        "A handoff needs someone to hand off to — pick at least two members.": "Serah-terima butuh seseorang untuk menerima — pilih minimal dua anggota.",
        "All target members answer at the same time — best for comparing takes.": "Semua anggota target menjawab bersamaan — terbaik untuk membandingkan pendapat.",
        "First member drafts → middle members cross-review → last member finalises.": "Anggota pertama membuat draf → anggota tengah saling me-review → anggota terakhir memfinalkan.",
        "Members can @mention another member in a reply to hand off automatically.": "Anggota bisa @mention anggota lain dalam balasan untuk serah-terima otomatis.",
        "Shared context, a role per member, group skills. Uses the saved members — save member changes first if you just made some.": "Konteks bersama, peran per anggota, skill grup. Memakai anggota tersimpan — simpan perubahan anggota dulu kalau baru kamu buat.",
        "Delete group": "Hapus grup",
        "Folded into the next prompt each member receives after you save — once per account, inside its own open chat, so that first reply carries a little extra quota.": "Dimasukkan ke prompt berikutnya yang diterima tiap anggota setelah kamu simpan — sekali per akun, di dalam chat terbukanya sendiri, jadi balasan pertama itu memakai sedikit kuota ekstra.",
        "Shared context": "Konteks bersama",
        "Project background, goals, constraints, or conclusions from past discussions…": "Latar proyek, tujuan, batasan, atau kesimpulan diskusi sebelumnya…",
        "Member roles": "Peran anggota",
        "No members left in the app — edit the group to add accounts before giving anyone a role.": "Tidak ada anggota tersisa di app — ubah grup untuk menambah akun sebelum memberi peran ke siapa pun.",
        "Free text, told to that member and listed for the others — “you are the security auditor” genuinely changes the answers. Leave blank for no role.": "Teks bebas, diberitahukan ke anggota itu dan didaftar untuk yang lain — “kamu auditor keamanan” benar-benar mengubah jawaban. Kosongkan untuk tanpa peran.",
        "Group skills": "Skill grup",
        "The Mac app imports these from a global skill library; this app has no library, so a skill here is written or pasted per group. Enabled skills are briefed to every member with the shared context.": "App Mac mengimpor ini dari pustaka skill global; app ini tidak punya pustaka, jadi skill di sini ditulis atau ditempel per grup. Skill yang aktif diberitahukan ke setiap anggota bersama konteks bersama.",
        "Add a skill": "Tambah skill",
        "Off — kept here, not briefed": "Mati — disimpan di sini, tidak diberitahukan",
        "e.g. Senior architect / Security auditor / Product manager": "mis. Arsitek senior / Auditor keamanan / Manajer produk",
        "Skill name": "Nama skill",
        "e.g. Code security review": "mis. Review keamanan kode",
        "One line: when should members use this?": "Satu baris: kapan anggota harus memakai ini?",
        "The skill itself — rules, checklists, house style. Pasting a SKILL.md body from the Mac app works.": "Skill-nya sendiri — aturan, checklist, gaya rumah. Menempel isi SKILL.md dari app Mac bisa.",
        "Off keeps the skill in the group without briefing it to anyone.": "Mati berarti skill tetap di grup tanpa diberitahukan ke siapa pun.",
        "New skill": "Skill baru",
        "Edit skill": "Ubah skill",
        "Parallel": "Paralel",
        "Review": "Review",
        "A2A relay": "Relay A2A",
        "Queued": "Antre",
        "Preparing": "Menyiapkan",
        "Sending": "Mengirim",
        "Waiting for reply": "Menunggu balasan",
        "Failed": "Gagal",
        "Needs sign-in": "Perlu masuk",
        "Timed out": "Kehabisan waktu",
        "Cancelled": "Dibatalkan",
        "Group no longer exists": "Grup sudah tidak ada",
        "It may have been deleted. Go back to see your other group chats.": "Mungkin sudah dihapus. Kembali untuk melihat chat grup lainnya.",
        "Save this round": "Simpan ronde ini",
        "How group chats work": "Cara kerja chat grup",
        "More": "Lainnya",
        "All target members respond in parallel.": "Semua anggota target merespons secara paralel.",
        "First member drafts → middle members cross-review → last member finalizes.": "Anggota pertama membuat draf → anggota tengah saling me-review → anggota terakhir memfinalkan.",
        "Members can @ another member in a reply to hand off automatically. Target one member to start a relay — @all leaves nobody to hand off to.": "Anggota bisa @ anggota lain dalam balasan untuk serah-terima otomatis. Targetkan satu anggota untuk memulai relay — @all tidak menyisakan siapa pun untuk serah-terima.",
        "Jump to latest message": "Lompat ke pesan terbaru",
        "Nothing was kept from this chat": "Tidak ada yang disimpan dari chat ini",
        "Ask a question below": "Ajukan pertanyaan di bawah",
        "This archived entry has no messages.": "Entri arsip ini tidak punya pesan.",
        "Type @ to mention a specific member, use @Muse auto-select to route by remaining quota, or send to all members — no mention means everyone answers.": "Ketik @ untuk menyebut anggota tertentu, pakai @Muse auto-select untuk diarahkan berdasarkan sisa kuota, atau kirim ke semua anggota — tanpa mention berarti semua menjawab.",
        "Archived group chat — read-only. It is kept for the answers, not for sending; start a new group to ask these accounts again.": "Chat grup arsip — hanya-baca. Disimpan untuk jawabannya, bukan untuk mengirim; mulai grup baru untuk bertanya ke akun-akun ini lagi.",
        "Another group chat is running. Draft here if you like — sending unlocks when that round finishes.": "Chat grup lain sedang berjalan. Buat draf di sini kalau mau — mengirim terbuka saat ronde itu selesai.",
        "None of this group's accounts still exist, so there is nobody to send to. Edit the group to add accounts back.": "Tidak ada akun grup ini yang masih ada, jadi tidak ada yang bisa dikirimi. Ubah grup untuk menambah akun kembali.",
        "@All members": "@Semua anggota",
        "@Muse auto-select": "@Muse pilih-otomatis",
        "Everyone in the group": "Semua orang di grup",
        "Auto-select by remaining quota": "Pilih otomatis berdasarkan sisa kuota",
        "Message the group… @member, @all, or @Muse": "Pesan ke grup… @anggota, @all, atau @Muse",
        "Send to group": "Kirim ke grup",
        "Not sent": "Tidak terkirim",
        "Could not retry": "Tidak bisa mencoba lagi",
        "Saved to shared context": "Tersimpan ke konteks bersama",
        "account deleted": "akun dihapus",
        "No reply came back.": "Tidak ada balasan yang kembali.",
        "Save context": "Simpan konteks",
        "Continue in account": "Lanjut di akun",
        "Auto-selected": "Dipilih otomatis",
        "Where your message goes": "Ke mana pesanmu pergi",
        "Who answers": "Siapa yang menjawab",
        "Modes and context": "Mode dan konteks",
        "Into each account's chat that is already open — it does not start a new chat. An account sitting on a page without a chat box, like Spaces or settings, is taken to muse.ai home first.": "Ke chat tiap akun yang sudah terbuka — tidak memulai chat baru. Akun yang sedang di halaman tanpa kotak chat, seperti Spaces atau pengaturan, dibawa ke beranda muse.ai dulu.",
        "An account with an unsent draft in its chat box is skipped, never overwritten. Its card says so, and Retry works once you have sent or cleared that draft.": "Akun dengan draf belum terkirim di kotak chatnya dilewati, tidak pernah ditimpa. Kartunya mengatakan itu, dan Coba lagi bisa dipakai setelah kamu mengirim atau menghapus draf itu.",
        "Keep this screen open while a round runs. The accounts' pages stay alive behind it; leaving can strand answers halfway.": "Biarkan layar ini terbuka selama ronde berjalan. Halaman akun tetap hidup di belakangnya; pergi bisa membuat jawaban tertahan di tengah jalan.",
        "Every account that answers spends its own quota.": "Setiap akun yang menjawab memakai kuotanya sendiri.",
        "No mention and no chips selected means all members. Chips above the composer pick targets without touching your text; mentions in the text work too — type @ and choose, names with spaces included.": "Tanpa mention dan tanpa chip dipilih berarti semua anggota. Chip di atas kotak pesan memilih target tanpa menyentuh teksmu; mention dalam teks juga bisa — ketik @ dan pilih, termasuk nama dengan spasi.",
        "@Muse auto-select routes to the member with the most quota left, instead of asking everyone.": "@Muse pilih-otomatis mengarahkan ke anggota dengan sisa kuota terbanyak, bukan bertanya ke semua.",
        "A2A handoff needs someone left to hand off to: @all will not relay, because everyone is already in. Target one member to start a relay, and they can @ the next member themselves.": "Serah-terima A2A butuh seseorang yang tersisa untuk menerima: @all tidak akan me-relay, karena semua sudah ikut. Targetkan satu anggota untuk memulai relay, dan mereka bisa @ anggota berikutnya sendiri.",
        "Parallel: all target members answer the same question. Review flow: the first member drafts, the middle members cross-review, the last one finalizes — member order is the pipeline.": "Paralel: semua anggota target menjawab pertanyaan yang sama. Alur review: anggota pertama membuat draf, anggota tengah saling me-review, yang terakhir memfinalkan — urutan anggota adalah pipelinenya.",
        "Save context keeps the start of a reply in the group's shared context, and Save this round keeps a summary of the latest answers. Members are given that context with later messages; the oldest entries fall off once it grows past 8,000 characters.": "Simpan konteks menyimpan awal balasan di konteks bersama grup, dan Simpan ronde ini menyimpan ringkasan jawaban terbaru. Anggota diberi konteks itu bersama pesan berikutnya; entri tertua hilang saat ukurannya melewati 8.000 karakter.",
        "How to get cookies": "Cara mendapatkan cookies",
        "What are cookies?": "Apa itu cookies?",
        "A small piece of text that proves you are already logged in. Copy it from your computer, paste it here, and this app opens the account — no password typing. Pick the one way below that fits you.": "Potongan teks kecil yang membuktikan kamu sudah login. Salin dari komputermu, tempel di sini, dan app ini membuka akunnya — tanpa mengetik password. Pilih satu cara di bawah yang cocok untukmu.",
        "Cookies are your login": "Cookies adalah login kamu",
        "Anyone who has them can open your account without your password. Never send them to anyone, and never paste them into a website, a chat, or an AI — only move them between your own devices.": "Siapa pun yang memilikinya bisa membuka akunmu tanpa password. Jangan pernah kirim ke siapa pun, dan jangan tempel ke website, chat, atau AI — hanya pindahkan antar perangkatmu sendiri.",
        "Easiest: one account from Muse Switcher on your Mac": "Paling gampang: satu akun dari Muse Switcher di Mac kamu",
        "Open Muse Switcher on your Mac. Click the account you want, so it opens and its card expands. Check that it is logged in — you can see its chats.": "Buka Muse Switcher di Mac kamu. Klik akun yang kamu mau, supaya terbuka dan kartunya mengembang. Pastikan sudah login — kamu bisa melihat chatnya.",
        "On that account's card, click the small cookie icon in the bottom row. When you hover over it, it says “Copy Cookie (Netscape)”. A message like “Copied 12 cookies (NETSCAPE)” appears. The cookies are now copied — you will not see them yet.": "Di kartu akun itu, klik ikon cookie kecil di baris bawah. Saat diarahkan, tulisannya “Copy Cookie (Netscape)”. Pesan seperti “Copied 12 cookies (NETSCAPE)” muncul. Cookies sekarang tersalin — kamu belum akan melihatnya.",
        "Get the copy to your iPhone. If your Mac and iPhone use the same Apple ID and are near each other, the copy usually appears on the iPhone by itself (Universal Clipboard) — just paste in the next step. If not, paste it into a note or text file on the Mac, AirDrop that file to your own iPhone, open it, and copy everything.": "Pindahkan salinannya ke iPhone kamu. Kalau Mac dan iPhone memakai Apple ID yang sama dan berdekatan, salinan biasanya muncul sendiri di iPhone (Universal Clipboard) — tinggal tempel di langkah berikutnya. Kalau tidak, tempel ke catatan atau file teks di Mac, AirDrop file itu ke iPhone kamu sendiri, buka, dan salin semuanya.",
        "Back here: type a name for the account, tap the “Paste cookies” box, and paste. Long lines of gibberish are normal. Do not edit or shorten them.": "Kembali di sini: ketik nama untuk akunnya, ketuk kotak “Tempel cookies”, dan tempel. Baris panjang yang terlihat acak itu normal. Jangan ubah atau persingkat.",
        "Tap “Import cookies”. The account is added and opened.": "Ketuk “Impor cookies”. Akun ditambahkan dan dibuka.",
        "The cookie icon only shows on the account that is currently open, so always click the right account first.": "Ikon cookie hanya tampil di akun yang sedang terbuka, jadi selalu klik akun yang benar dulu.",
        "All accounts at once: a backup file": "Semua akun sekaligus: file backup",
        "In Muse Switcher on your Mac, click the cloud icon at the top. When you hover over it, it says “Encrypted backup & WebDAV sync”.": "Di Muse Switcher di Mac kamu, klik ikon awan di atas. Saat diarahkan, tulisannya “Encrypted backup & WebDAV sync”.",
        "Find the card called “Plain cookies backup (JSON)” and click “Export all cookies”. Save the file. Its name looks like muse-switcher-cookies-2026-12-11.json.": "Cari kartu bernama “Plain cookies backup (JSON)” dan klik “Export all cookies”. Simpan filenya. Namanya seperti muse-switcher-cookies-2026-12-11.json.",
        "AirDrop that file to your own iPhone, so it ends up in the Files app.": "AirDrop file itu ke iPhone kamu sendiri, supaya berakhir di app Files.",
        "Back here, tap “Choose a file…” and pick it. Every account in the file is added, and accounts you already have are skipped.": "Kembali di sini, ketuk “Pilih file…” dan pilih file itu. Setiap akun di file ditambahkan, dan akun yang sudah kamu punya dilewati.",
        "Do not paste a backup file into the text box — always use “Choose a file…”. And the encrypted .musebackup file from that same page does not work in this app; you need the plain JSON one, so treat the file like a password and delete it when you are done.": "Jangan tempel file backup ke kotak teks — selalu pakai “Pilih file…”. Dan file .musebackup terenkripsi dari halaman yang sama tidak bekerja di app ini; kamu butuh yang JSON biasa, jadi perlakukan file itu seperti password dan hapus saat selesai.",
        "No desktop app? Copy from your browser": "Tidak punya app desktop? Salin dari browser kamu",
        "On your computer, open muse.ai in your browser and log in. Check that your chats load. Make sure it is the account you want.": "Di komputermu, buka muse.ai di browser dan masuk. Pastikan chatmu termuat. Pastikan itu akun yang kamu mau.",
        "Install a cookie exporter extension, for example Cookie Editor. Only get it from your browser's official extension store.": "Pasang ekstensi pengekspor cookie, misalnya Cookie Editor. Ambil hanya dari toko ekstensi resmi browser kamu.",
        "Keep the muse.ai tab open and in front, then open the extension. Export or copy ALL cookies for this site, as JSON. Button names differ per extension — look for words like “Export” or “Copy”, and choose JSON.": "Biarkan tab muse.ai terbuka dan di depan, lalu buka ekstensinya. Ekspor atau salin SEMUA cookies situs ini, sebagai JSON. Nama tombol berbeda tiap ekstensi — cari kata seperti “Export” atau “Copy”, dan pilih JSON.",
        "Move the text or file to your own iPhone the same way as above: your own clipboard, or AirDrop. Then paste it into the “Paste cookies” box here — or, if it is a .json file, use “Choose a file…”.": "Pindahkan teks atau file ke iPhone kamu sendiri dengan cara yang sama seperti di atas: clipboard kamu sendiri, atau AirDrop. Lalu tempel ke kotak “Tempel cookies” di sini — atau, kalau file .json, pakai “Pilih file…”.",
        "Type a name and tap “Import cookies”.": "Ketik nama dan ketuk “Impor cookies”.",
        "Export while you are on muse.ai, not on another site. One browser profile holds one Muse account, so repeat this per account.": "Ekspor saat kamu di muse.ai, bukan di situs lain. Satu profil browser menampung satu akun Muse, jadi ulangi ini per akun.",
        "What this app accepts": "Yang diterima app ini",
        "In the paste box:": "Di kotak tempel:",
        "A JSON array — text that starts with [ — like a browser extension export.": "Array JSON — teks yang diawali [ — seperti ekspor ekstensi browser.",
        "Netscape cookies.txt — lines separated by tabs. This is what the Mac app's cookie icon copies.": "Netscape cookies.txt — baris dipisah tab. Ini yang disalin ikon cookie app Mac.",
        "A raw cookie header, like name=value; name2=value2. This works, but it leaves out details, so JSON or Netscape is better.": "Header cookie mentah, seperti name=value; name2=value2. Ini bekerja, tapi meninggalkan detail, jadi JSON atau Netscape lebih baik.",
        "With “Choose a file…” (only .json files can be picked):": "Dengan “Pilih file…” (hanya file .json yang bisa dipilih):",
        "A Muse Switcher plain backup file — all its accounts are added, duplicates skipped.": "File backup biasa Muse Switcher — semua akunnya ditambahkan, duplikat dilewati.",
        "A .json file holding one account's cookies.": "File .json berisi cookies satu akun.",
        "If something goes wrong": "Kalau ada yang salah",
        "“No cookies found”": "“Tidak ada cookies ditemukan”",
        "The box was empty, only part of the text got copied, or a backup file was pasted as text. Copy again and paste everything without editing it. A backup file goes through “Choose a file…”, not the box.": "Kotaknya kosong, hanya sebagian teks tersalin, atau file backup ditempel sebagai teks. Salin lagi dan tempel semuanya tanpa mengubahnya. File backup lewat “Pilih file…”, bukan kotak.",
        "It still asks me to log in": "Masih meminta saya login",
        "The cookies are old or expired, the account was not logged in when you copied, or only some cookies came along. Easiest fix: just log in once inside this app. Or log in on the Mac or in the browser first, then copy fresh cookies — all of them — and import again.": "Cookies sudah lama atau kedaluwarsa, akun belum login saat kamu menyalin, atau hanya sebagian cookies ikut. Perbaikan paling gampang: login sekali di dalam app ini. Atau login di Mac atau browser dulu, lalu salin cookies segar — semuanya — dan impor lagi.",
        "It opened the wrong account": "Membuka akun yang salah",
        "The cookies came from a different account or browser profile. On the Mac, click the right account before the cookie icon. In a browser, check who is logged in on muse.ai before you export.": "Cookies berasal dari akun atau profil browser lain. Di Mac, klik akun yang benar sebelum ikon cookie. Di browser, cek siapa yang login di muse.ai sebelum ekspor.",
        "My file is greyed out": "File saya berwarna abu-abu",
        "The file picker only takes .json. For a .txt file, open it, copy everything, and paste it into the box instead. An encrypted .musebackup file is not accepted here — export the plain JSON backup instead.": "Pemilih file hanya menerima .json. Untuk file .txt, buka, salin semuanya, dan tempel ke kotak. File .musebackup terenkripsi tidak diterima di sini — ekspor backup JSON biasa.",
        "The pasted text looks like gibberish": "Teks yang ditempel terlihat acak",
        "That is normal. Cookies are meant for computers, not people. Leave the text exactly as it is.": "Itu normal. Cookies memang untuk komputer, bukan orang. Biarkan teksnya persis seperti itu.",
        "How to get a proxy": "Cara mendapatkan proxy",
        "What is a dedicated proxy?": "Apa itu proxy khusus?",
        "A go-between server for one account. That account's traffic leaves through the proxy's address (its IP) instead of your phone's, like the account is sitting in another city or country. Give each account its own proxy and they no longer share one IP. Accounts without a proxy keep using your normal connection.": "Server perantara untuk satu akun. Trafik akun itu keluar lewat alamat proxy (IP-nya), bukan IP HP kamu, seperti akun itu berada di kota atau negara lain. Beri tiap akun proxynya sendiri dan mereka tidak lagi berbagi satu IP. Akun tanpa proxy tetap memakai koneksi biasamu.",
        "Never use a free proxy for a logged-in account": "Jangan pernah pakai proxy gratis untuk akun yang sudah login",
        "Whoever runs the proxy can see which sites the account connects to and when, and a dishonest one can tamper with unencrypted traffic or harvest sessions. Free proxies are also shared by thousands of strangers, so their IP is usually already flagged, slow, or banned. A proxy you pay a known provider for is the only kind worth putting a login behind.": "Siapa pun yang menjalankan proxy bisa melihat situs apa yang dihubungi akun dan kapan, dan yang tidak jujur bisa mengutak-atik trafik tidak terenkripsi atau memanen sesi. Proxy gratis juga dipakai bersama ribuan orang asing, jadi IP-nya biasanya sudah kena flag, lambat, atau diblokir. Proxy yang kamu bayar ke provider dikenal adalah satu-satunya yang layak untuk login.",
        "Buying one (residential is the usual choice)": "Membeli satu (residential pilihan biasanya)",
        "Pick a proxy provider and a plan. For Muse accounts most people buy residential proxies — addresses that look like normal home internet — ideally static (the same IP every day) rather than rotating, so the account's location does not jump around.": "Pilih provider proxy dan paketnya. Untuk akun Muse kebanyakan orang membeli proxy residential — alamat yang terlihat seperti internet rumah biasa — idealnya static (IP sama tiap hari) bukan rotating, supaya lokasi akun tidak melompat-lompat.",
        "Choose the country or city you want the account to appear from, and how many proxies you need — one per account you want to separate.": "Pilih negara atau kota tempat akun ingin terlihat berasal, dan berapa proxy yang kamu butuh — satu per akun yang ingin dipisah.",
        "The provider gives you a host, a port, and usually a username and password, often as one line like this:": "Provider memberimu host, port, dan biasanya username dan password, sering dalam satu baris seperti ini:",
        "HTTP and SOCKS5 both work here. If the provider offers both for the same proxy, either is fine on iPhone — use the host and port that match the type you pick, they are often different ports.": "HTTP dan SOCKS5 keduanya bekerja di sini. Kalau provider menawarkan keduanya untuk proxy yang sama, mana pun boleh di iPhone — pakai host dan port yang cocok dengan tipe pilihanmu, portnya sering berbeda.",
        "Some providers authenticate by IP whitelist instead of a password: you register your own IP with them and leave username and password empty here. That breaks when your IP changes (mobile data changes it often), so username + password is easier on a phone.": "Sebagian provider autentikasi lewat whitelist IP, bukan password: kamu mendaftarkan IP kamu ke mereka dan mengosongkan username dan password di sini. Itu rusak saat IP kamu berubah (data seluler sering mengubahnya), jadi username + password lebih gampang di HP.",
        "Putting it on an account": "Memasangnya ke akun",
        "On the dashboard, long-press the account's card and tap “Dedicated proxy…”. Or tap Manage, then the … menu on the account's row. You can also paste a proxy address while adding a new account, so even the first sign-in uses it.": "Di dashboard, tekan lama kartu akun dan ketuk “Proxy khusus…”. Atau ketuk Kelola, lalu menu … di baris akun. Kamu juga bisa menempel alamat proxy saat menambahkan akun baru, supaya masuk pertama pun memakainya.",
        "Paste the whole line from your provider into “Paste what your provider gave you” and tap “Fill the fields from this”. Check the filled host, port, type and username look right.": "Tempel seluruh baris dari providermu ke “Tempel yang diberikan providermu” dan ketuk “Isi kolom dari teks ini”. Cek host, port, tipe, dan username yang terisi terlihat benar.",
        "Tap “Test connection”. “Proxy reachable” with a time in ms means the address and password work. Anything else, fix the fields before saving — the troubleshooting below covers the usual causes.": "Ketuk “Tes koneksi”. “Proxy reachable” dengan waktu dalam ms berarti alamat dan password bekerja. Selain itu, perbaiki kolomnya sebelum menyimpan — pemecahan masalah di bawah mencakup penyebab biasanya.",
        "Make sure the switch at the top is on, then Save. The account's card now shows a “Dedicated proxy” badge with the endpoint.": "Pastikan switch di atas menyala, lalu Simpan. Kartu akun sekarang menunjukkan lencana “Proxy khusus” dengan endpointnya.",
        "Open the account. Its page reloads once so everything — sign-in, chats, quota, group chats — goes through the proxy from then on. Your login is kept.": "Buka akunnya. Halamannya dimuat ulang sekali supaya semuanya — masuk, chat, kuota, chat grup — lewat proxy sejak saat itu. Loginmu tetap tersimpan.",
        "The password is stored in this iPhone's Keychain only. It is not in the cookie backup file, so after moving accounts to another device you type the proxy password there once more.": "Password disimpan hanya di Keychain iPhone ini. Tidak ada di file backup cookies, jadi setelah memindah akun ke perangkat lain kamu mengetik password proxy di sana sekali lagi.",
        "Test says “Proxy unavailable”": "Tes mengatakan “Proxy unavailable”",
        "The host, port, username or password is wrong, the proxy plan expired, or the provider only allows whitelisted IPs. Copy the line from the provider again exactly, check the type (HTTP vs SOCKS5) matches the port, and confirm the plan is still active.": "Host, port, username, atau password salah, paket proxy kedaluwarsa, atau provider hanya mengizinkan IP whitelist. Salin baris dari provider lagi persis, cek tipe (HTTP vs SOCKS5) cocok dengan port, dan pastikan paket masih aktif.",
        "The account page will not load at all": "Halaman akun tidak mau termuat sama sekali",
        "That is this app refusing to fall back to your real IP when the proxy is down — by design, so the account never leaks its real location by accident. Fix the proxy, or turn its switch off to use your normal connection again.": "Itu app ini menolak kembali ke IP aslimu saat proxy mati — memang disengaja, supaya akun tidak pernah membocorkan lokasi aslinya tanpa sengaja. Perbaiki proxynya, atau matikan switch-nya untuk memakai koneksi biasamu lagi.",
        "It asks me to sign in again": "Meminta saya masuk lagi",
        "A new IP can look like a new location to Muse, so a fresh sign-in or a security check the first time is normal. Sign in once through the proxy and it settles. Avoid switching one account between many IPs.": "IP baru bisa terlihat seperti lokasi baru bagi Muse, jadi masuk ulang atau cek keamanan pertama kali itu normal. Masuk sekali lewat proxy dan akan tenang. Hindari memindah satu akun antar banyak IP.",
        "Everything is slow": "Semuanya lambat",
        "Pick a proxy city closer to you, or a static residential plan instead of a rotating one. The test button's ms number is a quick way to compare.": "Pilih kota proxy yang lebih dekat denganmu, atau paket residential static bukan rotating. Angka ms tombol tes adalah cara cepat membandingkan.",
        "Update v%@ available": "Pembaruan v%@ tersedia",
        "You have v%@. On iOS the new version still installs via Sideloadly, AltStore or Xcode.": "Kamu punya v%@. Di iOS versi baru tetap dipasang lewat Sideloadly, AltStore, atau Xcode.",
        "Opens the v%@ release page in Safari": "Membuka halaman rilis v%@ di Safari",
        "%@ — %@%% left": "%@ — tersisa %@%%",
        "%@%% left": "tersisa %@%%",
        "1 account": "1 akun",
        "%@ accounts": "%@ akun",
        "%@ logged in · %@ quota checked": "%@ sudah login · kuota %@ dicek",
        "%@ of %@": "%@ dari %@",
        "No accounts match \"%@\"": "Tidak ada akun cocok dengan \"%@\"",
        "Try a different name or email, or clear the search to see all %@ accounts.": "Coba nama atau email lain, atau hapus pencarian untuk melihat semua %@ akun.",
        "Auto-approve %@ — tool Allow buttons are clicked automatically": "Auto-approve %@ — tombol Allow tool diklik otomatis",
        "Turn off auto-approve (%@)": "Matikan auto-approve (%@)",
        "Auto-approve %@": "Auto-approve %@",
        "Auto-approve for %@?": "Auto-approve untuk %@?",
        "Auto-approve %@ — turn off": "Auto-approve %@ — matikan",
        "Delete %@": "Hapus %@",
        "Checked %@": "Dicek %@",
        " · last opened %@": " · terakhir dibuka %@",
        "Imported %@ account(s) with %@ cookies, skipped %@ duplicate(s).": "Mengimpor %@ akun dengan %@ cookies, melewati %@ duplikat.",
        "Update v%@ available — see the banner at the top.": "Pembaruan v%@ tersedia — lihat banner di atas.",
        "You're on the latest version (%@).": "Kamu sudah di versi terbaru (%@).",
        "Actions for %@": "Aksi untuk %@",
        "%@ cookies": "%@ cookies",
        "Delete (%@)": "Hapus (%@)",
        "Delete %@ selected accounts": "Hapus %@ akun terpilih",
        "%@ of %@ selected": "%@ dari %@ dipilih",
        "Delete %@ accounts?": "Hapus %@ akun?",
        "Delete %@ accounts": "Hapus %@ akun",
        "Proxy — %@": "Proxy — %@",
        "Switch account, currently %@": "Ganti akun, saat ini %@",
        "Account %@": "Akun %@",
        "Delete “%@”": "Hapus “%@”",
        "The group and its whole message history (%@ %@), shared context and skills are removed from this iPhone. The accounts themselves, and the chats inside muse.ai, are untouched. This cannot be undone.": "Grup dan seluruh riwayat pesannya (%@ %@), konteks bersama, dan skill dihapus dari iPhone ini. Akunnya sendiri, dan chat di dalam muse.ai, tidak disentuh. Ini tidak bisa dibatalkan.",
        "message": "pesan",
        "messages": "pesan",
        "“%@” starts over: its messages here are cleared and every member is re-briefed on the next send. Members, roles and skills stay. Nothing is deleted inside the accounts' own muse.ai chats.": "“%@” mulai dari awal: pesannya di sini dihapus dan setiap anggota diberi pengarahan ulang pada kiriman berikutnya. Anggota, peran, dan skill tetap. Tidak ada yang dihapus di dalam chat muse.ai akun itu sendiri.",
        "“%@” is running — keep this screen open. You can read any group meanwhile, but sending waits until this round finishes, and Close is paused so the pages stay alive.": "“%@” sedang berjalan — biarkan layar ini terbuka. Kamu bisa membaca grup mana pun sementara itu, tapi mengirim menunggu sampai ronde ini selesai, dan Tutup dijeda supaya halaman tetap hidup.",
        "%@ members": "%@ anggota",
        "%@ member": "%@ anggota",
        " · %@ no longer in the app": " · %@ tidak lagi di app",
        " · %@ removed — edit to tidy up": " · %@ dihapus — ubah untuk merapikan",
        "Options for %@": "Opsi untuk %@",
        "Move %@ earlier": "Pindah %@ lebih awal",
        "Move %@ later": "Pindah %@ lebih akhir",
        "%@ picked": "%@ dipilih",
        "%@ former %@ deleted from the app and will be dropped when you save. Their old messages stay in the thread under their name.": "%@ mantan %@ dihapus dari app dan akan dibuang saat kamu simpan. Pesan lama mereka tetap di thread dengan nama mereka.",
        "member was": "anggota",
        "members were": "anggota",
        "1 hop": "1 lompatan",
        "%@ hops": "%@ lompatan",
        "Over the %@-character limit the Mac app uses — trim it to save. Nothing is cut off behind your back.": "Melebihi batas %@ karakter yang dipakai app Mac — persingkat untuk menyimpan. Tidak ada yang dipotong diam-diam.",
        "Background every member should know, up to %@ characters. It is sent into each account's open chat, so keep secrets you would not type there out of it.": "Latar yang harus diketahui setiap anggota, sampai %@ karakter. Ini dikirim ke chat terbuka tiap akun, jadi jangan masukkan rahasia yang tidak akan kamu ketik di sana.",
        "%@ on": "%@ menyala",
        "%@ enabled": "%@ aktif",
        "%@ characters": "%@ karakter",
        "Collaboration mode: %@": "Mode kolaborasi: %@",
        "Working — keep this screen open. Up to %@ accounts answer at once, the rest queue. The composer unlocks when the round ends.": "Bekerja — biarkan layar ini terbuka. Sampai %@ akun menjawab sekaligus, sisanya antre. Kotak pesan terbuka saat ronde berakhir.",
        "Queued — starts when a slot frees up. Only %@ accounts run at once, so nobody is left fighting for memory.": "Antre — mulai saat slot kosong. Hanya %@ akun berjalan sekaligus, jadi tidak ada yang berebut memori.",
        "At most %@ accounts run at the same time — every one is a full desktop muse.ai, which is real memory on a phone. The rest queue and start as slots free up.": "Paling banyak %@ akun berjalan bersamaan — setiap satu adalah muse.ai desktop penuh, yang memakan memori nyata di HP. Sisanya antre dan mulai saat slot kosong.",
        "Handoff %@": "Serah-terima %@",
        "To %@": "Ke %@",
        "%@ and its saved session cookies and quota are removed from this iPhone. This cannot be undone.": "%@ dan cookies sesi tersimpan serta kuotanya dihapus dari iPhone ini. Ini tidak bisa dibatalkan.",
        "%@ — these %@ accounts, their saved session cookies and quota are removed from this iPhone. This cannot be undone.": "%@ — %@ akun ini, cookies sesi tersimpan dan kuotanya dihapus dari iPhone ini. Ini tidak bisa dibatalkan.",
        " and %@ more": " dan %@ lagi",
        " and ": " dan ",
        ", and ": ", dan ",
        "account": "akun",
        "skill": "skill",
        "skills": "skill",
        "on": "menyala",
        "created": "dibuat",
        "active": "aktif",
        "archived, read-only": "diarsipkan, hanya-baca",
        ", running": ", berjalan",
        "Your draft is still here.": "Drafmu masih di sini.",
        "Dedicated proxy on, %@, %@ port %@": "Proxy khusus menyala, %@, %@ port %@",
        "%@, %@, %@ members, %@ messages%@": "%@, %@, %@ anggota, %@ pesan%@",
        "%@ members · %@ missing": "%@ anggota · %@ hilang",
        "\"%@\" does not look like a host. Use only the address, without http://, a port, or a path — for example gate.example.com.": "\"%@\" tidak terlihat seperti host. Pakai alamatnya saja, tanpa http://, port, atau path — misalnya gate.example.com.",
        "Monitor": "Monitor",
        "Sessions": "Sesi",
        "Settings": "Pengaturan",
        "All": "Semua",
        "Active": "Aktif",
        "All cards": "Semua Kartu",
        "Online · %@ accounts": "Online · %@ akun",
        "Online · 1 account": "Online · 1 akun",
        "Appearance": "Tampilan",
        "Light": "Terang",
        "Dark": "Gelap",
        "System": "Sistem",
        "Follow the iPhone setting, or always use light or dark. It applies right away and is saved on this iPhone.": "Ikut pengaturan iPhone, atau selalu terang atau gelap. Langsung berlaku dan tersimpan di iPhone ini.",
        "Account detail": "Detail akun",
        "Details": "Detail",
        "AUTO-APPROVE": "AUTO-APPROVE",
        "PROXY": "PROXY",
        "Encrypted backup": "Backup terenkripsi",
        "Export encrypted backup": "Ekspor backup terenkripsi",
        "Import encrypted backup": "Impor backup terenkripsi",
        "Backup password": "Password backup",
        "Password (at least 4 characters)": "Password (minimal 4 karakter)",
        "Repeat password": "Ulangi password",
        "Passwords do not match.": "Password tidak sama.",
        "Include group chats": "Sertakan group chats",
        "Group chats (members, history, roles, hop depth) are included. Thread bindings from desktop are not used on iPhone.": "Group chats (anggota, riwayat, peran, hop depth) ikut disertakan. Thread bindings dari desktop tidak dipakai di iPhone.",
        "Same .musebackup format as Mac and Windows. Auto-approve and proxy settings stay on this iPhone and are not included.": "Format .musebackup yang sama dengan Mac dan Windows. Pengaturan auto-approve dan proxy tetap di iPhone ini dan tidak ikut disertakan.",
        "Enter the password for this backup file. Accounts already on this iPhone are skipped; imported accounts start with auto-approve off and no proxy.": "Masukkan password file backup ini. Akun yang sudah ada di iPhone ini di-skip; akun hasil impor mulai dengan auto-approve mati dan tanpa proxy.",
        "The backup password must be at least 4 characters.": "Password backup minimal 4 karakter.",
        "This is not a .musebackup file.": "Ini bukan file .musebackup.",
        "The backup file is corrupted.": "File backup rusak.",
        "Decryption failed: wrong password or corrupted file.": "Dekripsi gagal: password salah atau file rusak.",
        "Imported %@ account(s) with %@ cookies, skipped %@ duplicate(s), added %@ group chat(s).": "Impor %@ akun dengan %@ cookies, skip %@ duplikat, tambah %@ group chat.",
        "Export": "Ekspor",
        "Import": "Impor",
        "Plain JSON backup": "Backup JSON biasa",
        "About": "Tentang",
        "Version %@": "Versi %@",
        "A fork of muse-switcher by lucaisgrowing (MIT). Each account keeps its own isolated session with the real desktop muse.ai.": "Fork dari muse-switcher oleh lucaisgrowing (MIT). Setiap akun punya sesi terisolasi sendiri dengan muse.ai desktop asli.",
        "Open release page": "Buka halaman rilis",
        "Sorted by Free plan quota left. Additional tokens are shown separately for each account, never combined.": "Diurutkan dari sisa quota Free plan terbanyak. Additional tokens ditampilkan terpisah per akun, tidak pernah digabung.",
        "Auto-approve status": "Status auto-approve",
        "%@ of %@ accounts have auto-approve on": "%@ dari %@ akun auto-approve-nya menyala",
        "Background mode": "Mode background",
        "Keep-awake is on — the screen stays on while the app is in front.": "Keep-awake menyala — layar tetap menyala selama app di depan.",
        "Keep-awake is off. iOS cannot run auto-approve in the background; turn it on to keep approvals clicking while you are away.": "Keep-awake mati. iOS tidak bisa menjalankan auto-approve di background; nyalakan supaya persetujuan tetap diklik saat kamu pergi.",
        "Recent auto-approvals": "Auto-approve terakhir",
        "Quota not checked yet — open the account to check.": "Quota belum dicek — buka akunnya untuk cek.",
        "Free plan": "Free plan",
        "Add account, import cookies or import a backup": "Tambah akun, impor cookies, atau impor backup",
        "Update v%@ — tap to open the release page": "Update v%@ — ketuk untuk buka halaman rilis",
        "No active accounts": "Tidak ada akun aktif",
        "Active shows accounts with auto-approve on or a live page. Switch to All to see every account.": "Aktif menampilkan akun dengan auto-approve menyala atau halaman yang sedang hidup. Pindah ke Semua untuk melihat semua akun.",
        "Check IP / test proxy…": "Cek IP / tes proxy…",
        "Proxy is off for this account.": "Proxy mati untuk akun ini.",
        "No proxy set for this account.": "Belum ada proxy untuk akun ini.",
        "Mode": "Mode",
        "Off": "Mati",
        "Last opened %@": "Terakhir dibuka %@",
        "Never opened on this iPhone": "Belum pernah dibuka di iPhone ini",
        "Add one or two in the Accounts tab, then come back.": "Tambah satu atau dua di tab Akun, lalu kembali ke sini.",
        "Could not create the encrypted backup.": "Tidak bisa membuat backup terenkripsi.",
        "Choose a .musebackup file": "Pilih file .musebackup",
        "Anyone with the file and its password is logged in as you. Keep both safe.": "Siapa pun yang punya file dan password-nya bisa login sebagai kamu. Jaga keduanya.",
        "A group is made of your Muse accounts, and there are none on this iPhone yet. Add one or two in the Accounts tab, then come back.": "Grup terdiri dari akun Muse kamu, dan belum ada satu pun di iPhone ini. Tambah satu atau dua di tab Akun, lalu kembali ke sini.",
        "Account %@ of %@": "Akun %@ dari %@",
        "Allow everything except “Always allow”.": "Izinkan semuanya kecuali “Always allow”.",
        "Approvals stay manual.": "Persetujuan tetap manual.",
        "Danger cards stay manual; publish/post/upload is allowed.": "Kartu berbahaya tetap manual; publish/post/upload diizinkan.",
        "From Mac, Windows, iOS or Android": "Dari Mac, Windows, iOS, atau Android",
        "Proxy settings and passwords stay on this iPhone and are not included in backups.": "Pengaturan dan password proxy tetap di iPhone ini dan tidak ikut backup.",
        "Reorder, rename, proxy or delete": "Urutkan, ganti nama, proxy, atau hapus",
        "The setting is local to this iPhone and is not included in backups. “Always allow” is never clicked automatically, in either mode.": "Pengaturan ini lokal di iPhone ini dan tidak ikut backup. “Always allow” tidak pernah diklik otomatis, di mode mana pun.",
    ]
}
