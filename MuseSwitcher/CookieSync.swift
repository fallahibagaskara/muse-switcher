import Foundation
import WebKit

/// Cookie conversion, parsing and backup import/export.
/// The backup JSON format is identical to the Mac app's, so backups move
/// freely between the Mac and iOS apps.
enum CookieSync {

    // MARK: - HTTPCookie <-> StoredCookie

    static func storedCookie(from cookie: HTTPCookie) -> StoredCookie {
        StoredCookie(
            name: cookie.name,
            value: cookie.value,
            domain: cookie.domain,
            path: cookie.path,
            expiresDate: cookie.expiresDate?.timeIntervalSince1970,
            isSecure: cookie.isSecure,
            isHTTPOnly: cookie.isHTTPOnly,
            sameSite: nil
        )
    }

    static func httpCookie(from stored: StoredCookie) -> HTTPCookie? {
        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: stored.name,
            .value: stored.value,
            .domain: stored.domain,
            .path: stored.path,
            .version: "0"
        ]
        if let expires = stored.expiresDate {
            properties[.expires] = Date(timeIntervalSince1970: expires)
        }
        // HTTPCookie properties take "TRUE"/"FALSE" strings for secure.
        properties[.secure] = stored.isSecure ? "TRUE" : "FALSE"
        return HTTPCookie(properties: properties)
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
                sameSite: item.sameSite
            )
        }
    }

    private static func parseNetscapeCookies(_ text: String) -> [StoredCookie] {
        var cookies: [StoredCookie] = []
        for line in text.components(separatedBy: .newlines) {
            let line = line.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            let fields = line.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
            // domain, flag, path, secure, expiration, name, value
            guard fields.count >= 7 else { continue }
            let expires = Double(fields[4])
            cookies.append(StoredCookie(
                name: fields[5],
                value: fields[6],
                domain: fields[0],
                path: fields[2],
                expiresDate: expires,
                isSecure: fields[3].uppercased() == "TRUE",
                isHTTPOnly: false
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
