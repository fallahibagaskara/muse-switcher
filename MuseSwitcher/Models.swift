import Foundation

/// Palette assigned to new accounts, in order.
let accountPalette: [String] = [
    "#3B82F6", "#22C55E", "#F59E0B", "#EF4444",
    "#8B5CF6", "#EC4899", "#14B8A6", "#F97316"
]

/// A single Muse account with its own isolated cookie jar.
/// Each account gets its own WKWebView + persistent WKWebsiteDataStore
/// (keyed by the account UUID), which is the source of truth for the login.
/// `cookies` below is only a guarded mirror, kept for backup export.
struct MuseAccount: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var email: String?
    var colorHex: String
    var cookies: [StoredCookie]
    var createdAt: Date
    var lastOpenedAt: Date?

    init(
        id: UUID = UUID(),
        name: String,
        email: String? = nil,
        colorHex: String,
        cookies: [StoredCookie] = [],
        createdAt: Date = Date(),
        lastOpenedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.email = email
        self.colorHex = colorHex
        self.cookies = cookies
        self.createdAt = createdAt
        self.lastOpenedAt = lastOpenedAt
    }

    var isLoggedIn: Bool { !cookies.isEmpty }
    var cookieCount: Int { cookies.count }
}

/// One stored cookie.
///
/// The coding keys match the Mac app's PlainCookieBackup format, so a backup
/// exported on the Mac can be imported here and vice versa.
struct StoredCookie: Codable, Equatable {
    var name: String
    var value: String
    var domain: String
    var path: String
    var expiresDate: TimeInterval?
    var isSecure: Bool
    var isHTTPOnly: Bool
    var sameSite: String?
    /// Optional on purpose: accounts.json written by older builds has
    /// neither field, and must keep decoding. Keys match the Mac app's
    /// CookieSpec (hostOnly / session).
    var hostOnly: Bool?
    var session: Bool?

    enum CodingKeys: String, CodingKey {
        case name
        case value
        case domain
        case path
        case expiresDate = "expirationDate"
        case isSecure = "secure"
        case isHTTPOnly = "httpOnly"
        case sameSite
        case hostOnly
        case session
    }

    init(
        name: String,
        value: String,
        domain: String,
        path: String = "/",
        expiresDate: TimeInterval? = nil,
        isSecure: Bool = false,
        isHTTPOnly: Bool = false,
        sameSite: String? = nil,
        hostOnly: Bool? = nil,
        session: Bool? = nil
    ) {
        self.name = name
        self.value = value
        self.domain = domain
        self.path = path
        self.expiresDate = expiresDate
        self.isSecure = isSecure
        self.isHTTPOnly = isHTTPOnly
        self.sameSite = sameSite
        self.hostOnly = hostOnly
        self.session = session
    }
}

/// Plain (unencrypted) backup format, identical to the Mac app's export.
/// Treat a backup file like a password: whoever holds it is logged in.
struct PlainCookieBackup: Codable {
    var app: String = "Muse Switcher"
    var version: Int = 1
    var exportedAt: String
    var accounts: [PlainCookieBackupAccount]
}

struct PlainCookieBackupAccount: Codable {
    var name: String
    var email: String?
    var cookies: [StoredCookie]
}

/// What the sidebar has selected.
enum SidebarSelection: Hashable {
    case dashboard
    case account(UUID)
}
