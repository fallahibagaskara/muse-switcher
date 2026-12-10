# Muse Switcher for iOS

A personal native iOS version of Muse Switcher. Not on the App Store — build it
yourself in Xcode and install it on your own iPhone.

It shows the **real desktop muse.ai UI** (Spaces, Library, checking Muse's work,
everything) inside a native shell: each account gets its own isolated WKWebView
with its own cookie jar, so switching accounts is one tap in the sidebar and
never logs you out of the others.

## Features

- **Desktop muse.ai in a native shell** — the web view requests the desktop site,
  so you get the full desktop UI, not the mobile relay UI.
- **Per-account isolation** — one WKWebView + non-persistent data store per
  account; cookies are saved to disk when the app backgrounds or you switch
  accounts, and restored before the next load.
- **Dashboard home** — account cards with login status, cookie count and last
  opened time.
- **Add accounts** — log in inside the app, or import cookies (JSON array,
  Netscape cookies.txt, or a raw `Cookie:` header, e.g. from the Cookie Editor
  extension on your Mac).
- **Reorder, rename, delete** accounts from the sidebar.
- **Plain cookies backup (JSON)** — export all accounts, import a backup.
  The format is identical to the Mac app's, so backups move between the Mac
  and iPhone apps.

## Requirements

- A Mac with **Xcode 16** (free from the App Store)
- An iPhone with **iOS 17 or later**
- An Apple ID (free) for personal installation

## Build & install (Xcode, free Apple ID)

1. Clone this repo and open `MuseSwitcher.xcodeproj` in Xcode.
2. Select the **MuseSwitcher** target → **Signing & Capabilities** → check
   **Automatically manage signing** and pick your personal Team (your Apple ID).
   If Xcode complains about the bundle identifier, change it to something
   unique, e.g. `com.<yourname>.muse-switcher`.
3. Connect your iPhone with a cable, select it as the run destination
   (top bar, next to the scheme), then press **Run** (⌘R).
4. On the iPhone, go to **Settings → General → VPN & Device Management**,
   trust your Apple ID as a developer, then open the app.

Apps installed with a free Apple ID expire after **7 days**. Re-run from Xcode
to refresh, or use AltStore (it refreshes automatically over Wi-Fi).

## CI

Every push to `main` builds the app for the iOS Simulator on GitHub Actions
(`.github/workflows/build-ios.yml`, unsigned). Green CI means the project
compiles; installing on a real iPhone still needs Xcode signing above.

## What it is not (yet)

- No quota tracking or auto-switch to the fullest account (the Mac app reads
  the quota indicator from the page DOM; not ported here yet).
- No group chat, skills, or Phone Link relay — this app *is* the phone client.
- No App Store distribution by design.

## License

MIT. The macOS fork this is based on is at
https://github.com/fallahibagaskara/muse-switcher.
