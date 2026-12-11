import Foundation
import WebKit

/// Cookie conversion, parsing and backup import/export.
/// The backup JSON format is identical to the Mac app's, so backups move
/// freely between the Mac and iOS apps.
enum CookieSync {

    // MARK: - HTTPCookie <-> StoredCookie

    /// Faithful conversion, same logic as the Mac app's cookieSpec(from:)
    /// in CookieAndCrypto.swift. The old version dropped sameSite, hostOnly
    /// and session on every save.
    static func storedCookie(from cookie: HTTPCookie) -> StoredCookie {
        StoredCookie(
            name: cookie.name,
            value: cookie.value,
            domain: cookie.domain,
            path: cookie.path,
            expiresDate: cookie.expiresDate?.timeIntervalSince1970,
            isSecure: cookie.isSecure,
            isHTTPOnly: cookie.isHTTPOnly,
            sameSite: cookie.sameSitePolicy == .sameSiteStrict ? "strict" : (cookie.sameSitePolicy == .sameSiteLax ? "lax" : "unspecified"),
            hostOnly: !cookie.domain.hasPrefix("."),
            session: cookie.isSessionOnly
        )
    }

    /// Same logic as the Mac app's makeHTTPCookie(from:). The old version
    /// always set a Domain attribute (WebKit rejects __Host- cookies that
    /// carry one, so those logins silently never restored), always wrote
    /// .secure "TRUE"/"FALSE" and .version "0", and dropped HttpOnly and
    /// SameSite entirely.
    static func httpCookie(from stored: StoredCookie) -> HTTPCookie? {
        // __Host- / __Secure- cookies can only ever have been set Secure,
        // and __Host- only with Path=/. Enforce it so a backup that lost
        // those attributes still restores instead of being rejected.
        let isHostCookie = stored.name.hasPrefix("__Host-")
        let secure = stored.isSecure || isHostCookie || stored.name.hasPrefix("__Secure-")
        let path = isHostCookie ? "/" : (stored.path.isEmpty ? "/" : stored.path)
        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: stored.name,
            .value: stored.value,
            .path: path
        ]
        if stored.hostOnly == true || isHostCookie {
            // originURL instead of Domain: host-only, no Domain attribute.
            let host = String(stored.domain.drop(while: { $0 == "." }))
            if let url = URL(string: "\(secure ? "https" : "http")://\(host)\(path)") {
                properties[.originURL] = url
            } else {
                properties[.domain] = stored.domain
            }
        } else {
            properties[.domain] = stored.domain
        }
        if secure { properties[.secure] = "TRUE" }
        if stored.isHTTPOnly { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
        if stored.session != true, let expires = stored.expiresDate {
            properties[.expires] = Date(timeIntervalSince1970: expires)
        }
        if let sameSite = stored.sameSite?.lowercased() {
            if sameSite == "lax" { properties[.sameSitePolicy] = HTTPCookieStringPolicy.sameSiteLax }
            else if sameSite == "strict" { properties[.sameSitePolicy] = HTTPCookieStringPolicy.sameSiteStrict }
            // "none" / "unspecified": HTTPCookieStringPolicy has no case for
            // them, same as the Mac app.
        }
        return HTTPCookie(properties: properties)
    }

    /// Does this cookie name look like a login/session cookie? Verbatim from
    /// the Mac app's isAuthCookieName (CookieAndCrypto.swift). Used only by
    /// the mirror guard in AccountStore.updateCookies.
    static func isAuthCookieName(_ name: String) -> Bool {
        let lower = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let authKw = ["session", "sess", "token", "auth", "jwt", "refresh", "oauth", "oidc", "sso", "login", "credential", "bearer"]
        if authKw.contains(where: { lower.contains($0) }) { return true }
        return ["sid", "c_user", "xs"].contains(lower) ||
            lower.hasSuffix(".sid") || lower.hasSuffix("_sid") || lower.hasSuffix("-sid") ||
            lower.hasPrefix("__secure-") || lower.hasPrefix("__host-")
    }

    // MARK: - Parsing pasted cookie text

    /// Accepts three formats and returns the cookies found, if any:
    /// 1. JSON array (Cookie Editor / browser extension export)
    /// 2. Netscape cookies.txt (tab-separated lines)
    /// 3. Raw header: name=value; name2=value2
    static func parseCookieInput(_ text: String) -> [StoredCookie] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        if trimmed.hasPrefix("[") {
            if let cookies = parseJSONCookies(trimmed), !cookies.isEmpty {
                return cookies
            }
        }
        if trimmed.contains("\t") {
            let cookies = parseNetscapeCookies(trimmed)
            if !cookies.isEmpty {
                return cookies
            }
        }
        return parseRawHeaderCookies(trimmed)
    }

    private struct ImportedCookie: Decodable {
        var name: String
        var value: String
        var domain: String?
        var path: String?
        var secure: Bool?
        var httpOnly: Bool?
        var expirationDate: Double?
        var sameSite: String?
        var hostOnly: Bool?
        var session: Bool?
    }

    private static func parseJSONCookies(_ text: String) -> [StoredCookie]? {
        guard let data = text.data(using: .utf8) else { return nil }
        guard let imported = try? JSONDecoder().decode([ImportedCookie].self, from: data) else { return nil }
        return imported.map { item in
            StoredCookie(
                name: item.name,
                value: item.value,
                domain: item.domain ?? ".muse.ai",
                path: item.path ?? "/",
                expiresDate: item.expirationDate,
                isSecure: item.secure ?? false,
                isHTTPOnly: item.httpOnly ?? false,
                sameSite: item.sameSite,
                hostOnly: item.hostOnly,
                session: item.session
            )
        }
    }

    private static func parseNetscapeCookies(_ text: String) -> [StoredCookie] {
        var cookies: [StoredCookie] = []
        for line in text.components(separatedBy: .newlines) {
            var line = line.trimmingCharacters(in: .whitespaces)
            // Netscape files mark HttpOnly cookies with a "#HttpOnly_" prefix
            // on the domain. Treating those lines as comments threw away
            // exactly the login cookies.
            var httpOnly = false
            if line.hasPrefix("#HttpOnly_") {
                httpOnly = true
                line = String(line.dropFirst("#HttpOnly_".count))
            }
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            let fields = line.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
            // domain, include-subdomains flag, path, secure, expiration, name, value
            guard fields.count >= 7 else { continue }
            // Expiration 0 means "session cookie", not 1 January 1970.
            let rawExpires = Double(fields[4])
            let expires = (rawExpires != nil && rawExpires! > 0) ? rawExpires : nil
            cookies.append(StoredCookie(
                name: fields[5],
                value: fields[6],
                domain: fields[0],
                path: fields[2],
                expiresDate: expires,
                isSecure: fields[3].uppercased() == "TRUE",
                isHTTPOnly: httpOnly,
                sameSite: nil,
                hostOnly: fields[1].uppercased() != "TRUE",
                session: expires == nil
            ))
        }
        return cookies
    }

    private static func parseRawHeaderCookies(_ text: String) -> [StoredCookie] {
        var cookies: [StoredCookie] = []
        for part in text.components(separatedBy: ";") {
            let pair = part.trimmingCharacters(in: .whitespaces)
            guard let equals = pair.firstIndex(of: "=") else { continue }
            let name = String(pair[..<equals]).trimmingCharacters(in: .whitespaces)
            let value = String(pair[pair.index(after: equals)...]).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            cookies.append(StoredCookie(name: name, value: value, domain: ".muse.ai", path: "/"))
        }
        return cookies
    }

    // MARK: - Backup export / import

    static func exportData(accounts: [MuseAccount]) -> Data? {
        let formatter = ISO8601DateFormatter()
        let backup = PlainCookieBackup(
            exportedAt: formatter.string(from: Date()),
            accounts: accounts.map { account in
                PlainCookieBackupAccount(name: account.name, email: account.email, cookies: account.cookies)
            }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(backup)
    }

    /// Decodes a backup file, skipping accounts whose name or email already exists.
    /// Returns the accounts to add and how many duplicates were skipped.
    static func importData(_ data: Data, existing: [MuseAccount]) -> (added: [MuseAccount], skipped: Int) {
        guard let backup = try? JSONDecoder().decode(PlainCookieBackup.self, from: data) else {
            return ([], 0)
        }
        var added: [MuseAccount] = []
        var skipped = 0
        var knownNames = Set(existing.map { $0.name.trimmingCharacters(in: .whitespaces).lowercased() })
        var knownEmails = Set(existing.compactMap { $0.email?.trimmingCharacters(in: .whitespaces).lowercased() })
        for item in backup.accounts {
            let nameKey = item.name.trimmingCharacters(in: .whitespaces).lowercased()
            let emailKey = item.email?.trimmingCharacters(in: .whitespaces).lowercased()
            if knownNames.contains(nameKey) || (emailKey != nil && knownEmails.contains(emailKey!)) {
                skipped += 1
                continue
            }
            knownNames.insert(nameKey)
            if let emailKey = emailKey {
                knownEmails.insert(emailKey)
            }
            added.append(MuseAccount(
                name: item.name,
                email: item.email,
                colorHex: accountPalette[(existing.count + added.count) % accountPalette.count],
                cookies: item.cookies
            ))
        }
        return (added, skipped)
    }
}
