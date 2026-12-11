import SwiftUI
import UIKit

/// Plain-language help for "Import cookies", opened from the add-account
/// sheet. Written for someone who has never heard the word "cookie" outside
/// a bakery: short sentences, numbered steps, and the exact button names
/// from the desktop app (checked against its renderer: the account card's
/// "Copy Cookie (Netscape)" icon, and "Export all cookies" inside the
/// "Plain cookies backup (JSON)" card on the sync page).
///
/// The accepted formats mirror CookieSync.parseCookieInput exactly — a JSON
/// array, Netscape cookies.txt, or a raw name=value header in the paste box,
/// and .json only in the file picker (a plain Muse Switcher backup or a
/// cookie JSON array). If that parser ever changes, change this text too.
struct CookieTutorialView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    securityWarning
                    desktopOneAccount
                    desktopAllAccounts
                    browserMethod
                    acceptedFormats
                    troubleshooting
                    indonesianSummary
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("How to get cookies")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    // MARK: - Top

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "questionmark.circle.fill")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 60, height: 60)
                .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(AppTheme.heroGradient))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("What are cookies?")
                    .font(.title3.weight(.bold))
                Text("A small piece of text that proves you are already logged in. Copy it from your computer, paste it here, and this app opens the account — no password typing. Pick the one way below that fits you.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }

    private var securityWarning: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.title3)
                .foregroundStyle(Color.red)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Cookies are your login")
                    .font(.subheadline.weight(.bold))
                Text("Anyone who has them can open your account without your password. Never send them to anyone, and never paste them into a website, a chat, or an AI — only move them between your own devices.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
                .fill(Color.red.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
                .stroke(Color.red.opacity(0.25), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }

    // MARK: - The three ways

    private var desktopOneAccount: some View {
        card(
            title: "Easiest: one account from Muse Switcher on your Mac",
            icon: "laptopcomputer",
            tint: .indigo
        ) {
            step(1, "Open Muse Switcher on your Mac. Click the account you want, so it opens and its card expands. Check that it is logged in — you can see its chats.")
            step(2, "On that account's card, click the small cookie icon in the bottom row. When you hover over it, it says “Copy Cookie (Netscape)”. A message like “Copied 12 cookies (NETSCAPE)” appears. The cookies are now copied — you will not see them yet.")
            step(3, "Get the copy to your iPhone. If your Mac and iPhone use the same Apple ID and are near each other, the copy usually appears on the iPhone by itself (Universal Clipboard) — just paste in the next step. If not, paste it into a note or text file on the Mac, AirDrop that file to your own iPhone, open it, and copy everything.")
            step(4, "Back here: type a name for the account, tap the “Paste cookies” box, and paste. Long lines of gibberish are normal. Do not edit or shorten them.")
            step(5, "Tap “Import cookies”. The account is added and opened.")
            note("The cookie icon only shows on the account that is currently open, so always click the right account first.")
        }
    }

    private var desktopAllAccounts: some View {
        card(
            title: "All accounts at once: a backup file",
            icon: "tray.and.arrow.down.fill",
            tint: .blue
        ) {
            step(1, "In Muse Switcher on your Mac, click the cloud icon at the top. When you hover over it, it says “Encrypted backup & WebDAV sync”.")
            step(2, "Find the card called “Plain cookies backup (JSON)” and click “Export all cookies”. Save the file. Its name looks like muse-switcher-cookies-2026-12-11.json.")
            step(3, "AirDrop that file to your own iPhone, so it ends up in the Files app.")
            step(4, "Back here, tap “Choose a file…” and pick it. Every account in the file is added, and accounts you already have are skipped.")
            note("Do not paste a backup file into the text box — always use “Choose a file…”. And the encrypted .musebackup file from that same page does not work in this app; you need the plain JSON one, so treat the file like a password and delete it when you are done.")
        }
    }

    private var browserMethod: some View {
        card(
            title: "No desktop app? Copy from your browser",
            icon: "globe",
            tint: .teal
        ) {
            step(1, "On your computer, open muse.ai in your browser and log in. Check that your chats load. Make sure it is the account you want.")
            step(2, "Install a cookie exporter extension, for example Cookie Editor. Only get it from your browser's official extension store.")
            step(3, "Keep the muse.ai tab open and in front, then open the extension. Export or copy ALL cookies for this site, as JSON. Button names differ per extension — look for words like “Export” or “Copy”, and choose JSON.")
            step(4, "Move the text or file to your own iPhone the same way as above: your own clipboard, or AirDrop. Then paste it into the “Paste cookies” box here — or, if it is a .json file, use “Choose a file…”.")
            step(5, "Type a name and tap “Import cookies”.")
            note("Export while you are on muse.ai, not on another site. One browser profile holds one Muse account, so repeat this per account.")
        }
    }

    // MARK: - Reference

    private var acceptedFormats: some View {
        card(
            title: "What this app accepts",
            icon: "checkmark.seal.fill",
            tint: .green
        ) {
            Text("In the paste box:")
                .font(.subheadline.weight(.semibold))
            bullet("A JSON array — text that starts with [ — like a browser extension export.")
            bullet("Netscape cookies.txt — lines separated by tabs. This is what the Mac app's cookie icon copies.")
            bullet("A raw cookie header, like name=value; name2=value2. This works, but it leaves out details, so JSON or Netscape is better.")
            Text("With “Choose a file…” (only .json files can be picked):")
                .font(.subheadline.weight(.semibold))
                .padding(.top, 4)
            bullet("A Muse Switcher plain backup file — all its accounts are added, duplicates skipped.")
            bullet("A .json file holding one account's cookies.")
        }
    }

    private var troubleshooting: some View {
        card(
            title: "If something goes wrong",
            icon: "wrench.and.screwdriver.fill",
            tint: .orange
        ) {
            problem(
                "“No cookies found”",
                "The box was empty, only part of the text got copied, or a backup file was pasted as text. Copy again and paste everything without editing it. A backup file goes through “Choose a file…”, not the box."
            )
            problem(
                "It still asks me to log in",
                "The cookies are old or expired, the account was not logged in when you copied, or only some cookies came along. Easiest fix: just log in once inside this app. Or log in on the Mac or in the browser first, then copy fresh cookies — all of them — and import again."
            )
            problem(
                "It opened the wrong account",
                "The cookies came from a different account or browser profile. On the Mac, click the right account before the cookie icon. In a browser, check who is logged in on muse.ai before you export."
            )
            problem(
                "My file is greyed out",
                "The file picker only takes .json. For a .txt file, open it, copy everything, and paste it into the box instead. An encrypted .musebackup file is not accepted here — export the plain JSON backup instead."
            )
            problem(
                "The pasted text looks like gibberish",
                "That is normal. Cookies are meant for computers, not people. Leave the text exactly as it is."
            )
        }
    }

    private var indonesianSummary: some View {
        card(
            title: "Ringkasan (Bahasa Indonesia)",
            icon: "text.book.closed.fill",
            tint: .purple
        ) {
            step(1, "Paling gampang dari Muse Switcher di Mac: klik akun yang mau dipindah sampai kartunya terbuka dan pastikan sudah login, lalu klik ikon cookie kecil di kartu itu (“Copy Cookie (Netscape)”). Cookies langsung ter-copy.")
            step(2, "Pindahkan ke iPhone sendiri: kalau satu Apple ID biasanya copy-nya nyambung sendiri (Universal Clipboard), atau paste ke file teks lalu AirDrop ke iPhone sendiri.")
            step(3, "Di app ini: isi nama, paste ke kotak “Paste cookies” tanpa diedit, lalu tap “Import cookies”. Teks panjang kayak acak-acakan itu normal.")
            bullet("Semua akun sekaligus: di Mac klik ikon awan di atas, cari “Plain cookies backup (JSON)”, klik “Export all cookies”, AirDrop file .json-nya, lalu di sini pakai “Choose a file…” — jangan di-paste ke kotak teks.")
            bullet("Dari browser: login dulu di muse.ai, lalu pakai ekstensi cookie exporter (misalnya Cookie Editor) untuk ekspor SEMUA cookie situs itu sebagai JSON, baru paste di sini.")
            bullet("Kalau tetap diminta login, cookies-nya sudah kedaluwarsa atau kepotong — login sekali di app ini, atau copy ulang yang masih segar.")
            note("Penting: cookies itu sama dengan login kamu. Siapa pun yang punya bisa masuk akunmu tanpa password, jadi jangan kirim ke siapa pun dan jangan paste ke website atau chat.")
        }
    }

    // MARK: - Pieces

    private func card<Content: View>(
        title: String,
        icon: String,
        tint: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(tint))
                    .accessibilityHidden(true)
                Text(title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .appCard()
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(AppTheme.heroGradient))
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Step \(number). \(text)")
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(Color.secondary)
                .frame(width: 5, height: 5)
                .padding(.top, 7)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func problem(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lightbulb.fill")
                .font(.subheadline)
                .foregroundStyle(Color.orange)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}
