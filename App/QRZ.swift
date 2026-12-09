import CryptoKit
import Foundation
import Security
import TOMLKit

/**
 * The QRZ.com login used to look up a ham's email address by callsign. The user name is a setting and the password
 * is kept in the Keychain (on the Mac, the data-protection keychain, falling back to the login keychain for a
 * build without a team signature).
 *
 * For compatibility, a login in settings.toml is read too:
 *
 *     [qrz]
 *     username = "KC9KKO"
 *     password = "…"
 *
 * The Keychain's login is used when there is one; otherwise settings.toml's. When both are present and differ,
 * Send email asks which to use (`conflict`); keeping the Keychain's is remembered until settings.toml changes.
 * The app never writes the password into settings.toml, but a [qrz] section placed there is kept when the app
 * rewrites the file.
 */
enum QRZAccount {
    struct Login: Equatable {
        let username: String
        let password: String
    }

    static let userKey = "qrzUsername"
    private static let service = "com.kc9kko.APRSERJi.qrz"
    private static let keptKeychainKey = "qrzKeptKeychainOverTOML"

    static var username: String {
        (UserDefaults.standard.string(forKey: userKey) ?? "").trimmingCharacters(in: .whitespaces)
    }

    /** The login saved in the Keychain (user name in settings, password in the Keychain). */
    static var keychainLogin: Login? {
        guard !username.isEmpty, let password = keychainPassword, !password.isEmpty else { return nil }
        return Login(username: username, password: password)
    }

    /** A [qrz] login in settings.toml, if the file has a complete one. */
    static var tomlLogin: Login? { QRZSettingsFile.login() }

    /** The login lookups use: the Keychain's, otherwise settings.toml's. */
    static var login: Login? { keychainLogin ?? tomlLogin }

    static var isConfigured: Bool { login != nil }

    /** Both logins exist and differ, and the user hasn't already chosen the Keychain's for this settings.toml. */
    static var conflict: (keychain: Login, toml: Login)? {
        guard let keychain = keychainLogin, let toml = tomlLogin, keychain != toml,
              UserDefaults.standard.string(forKey: keptKeychainKey) != fingerprint(toml) else { return nil }
        return (keychain, toml)
    }

    /** Resolves a conflict by copying settings.toml's login into the Keychain. */
    static func useTOML() {
        guard let toml = tomlLogin else { return }
        save(username: toml.username, password: toml.password)
    }

    /** Resolves a conflict by keeping the Keychain's login (asked again only if settings.toml's changes). */
    static func keepKeychain() {
        guard let toml = tomlLogin else { return }
        UserDefaults.standard.set(fingerprint(toml), forKey: keptKeychainKey)
    }

    private static func fingerprint(_ login: Login) -> String {
        SHA256.hash(data: Data((login.username + "\n" + login.password).utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func query(modern: Bool) -> [String: Any] {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: "QRZ.com"]
        #if os(macOS)
        if modern { query[kSecUseDataProtectionKeychain as String] = true }
        #endif
        return query
    }

    private static var modes: [Bool] {
        #if os(macOS)
        return [true, false]
        #else
        return [true]
        #endif
    }

    private static var keychainPassword: String? {
        for modern in modes {
            var request = query(modern: modern)
            request[kSecReturnData as String] = true
            request[kSecMatchLimit as String] = kSecMatchLimitOne
            var result: AnyObject?
            if SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
               let data = result as? Data, let text = String(data: data, encoding: .utf8) {
                return text
            }
        }
        return nil
    }

    @discardableResult
    static func save(username: String, password: String) -> Bool {
        UserDefaults.standard.set(username.trimmingCharacters(in: .whitespaces), forKey: userKey)
        guard let data = password.data(using: .utf8) else { return false }
        for modern in modes {
            SecItemDelete(query(modern: modern) as CFDictionary)
            var item = query(modern: modern)
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            item[kSecAttrLabel as String] = "APRSERJi QRZ.com password"
            if SecItemAdd(item as CFDictionary, nil) == errSecSuccess {
                Task { await QRZClient.shared.forgetSession() }
                return true
            }
        }
        return false
    }

    /** Removes the Keychain's login (a login in settings.toml stays, and is used if present). */
    static func forget() {
        UserDefaults.standard.removeObject(forKey: userKey)
        for modern in modes { SecItemDelete(query(modern: modern) as CFDictionary) }
        Task { await QRZClient.shared.forgetSession() }
    }
}

/** Reads the [qrz] section of settings.toml (Application Support), as APRSERJi and APRSERJ64 share that file. */
enum QRZSettingsFile {
    static func login() -> QRZAccount.Login? {
        guard let support = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                         appropriateFor: nil, create: false) else { return nil }
        let folder = Tour.enabled ? "APRSERJi-Tour" : "APRSERJi"
        let url = support.appendingPathComponent(folder, isDirectory: true).appendingPathComponent("settings.toml")
        guard let data = try? Data(contentsOf: url), data.count <= 2 * 1024 * 1024,
              let text = String(data: data, encoding: .utf8) else { return nil }
        return login(in: text)
    }

    static func login(in text: String) -> QRZAccount.Login? {
        guard let root = try? TOMLTable(string: text), let qrz = root["qrz"]?.table,
              let user = qrz["username"]?.string?.trimmingCharacters(in: .whitespaces), !user.isEmpty,
              let password = qrz["password"]?.string, !password.isEmpty else { return nil }
        return QRZAccount.Login(username: user, password: password)
    }
}

/** What QRZ.com knows about a callsign that Send email can use. */
struct QRZEntry: Equatable {
    let callsign: String
    let name: String
    let email: String?
}

/**
 * QRZ.com's XML callsign lookup (xmldata.qrz.com): log in once for a session key, then look up callsigns with
 * it, logging in again when the key expires. Email addresses are only returned to QRZ XML subscribers, and only
 * when the ham lists one.
 */
actor QRZClient {
    static let shared = QRZClient()
    private static let endpoint = URL(string: "https://xmldata.qrz.com/xml/current/")!
    private var sessionKey: String?

    enum Failure: LocalizedError {
        case notConfigured, message(String)
        var errorDescription: String? {
            switch self {
            case .notConfigured: return "Enter your QRZ.com login first."
            case .message(let text): return text
            }
        }
    }

    func forgetSession() { sessionKey = nil }

    func lookup(_ callsign: String) async throws -> QRZEntry {
        let call = callsign.uppercased().trimmingCharacters(in: .whitespaces)
        for attempt in 0..<2 {
            let key = try await session()
            let fields = try await request(["s": key, "callsign": call])
            if let error = fields["Error"], fields["call"] == nil {
                // An expired or rejected key: log in again once.
                if attempt == 0, fields["Key"] == nil || error.localizedCaseInsensitiveContains("session") {
                    sessionKey = nil
                    continue
                }
                throw Failure.message("QRZ.com: \(error)")
            }
            let name = [fields["fname"], fields["name"]].compactMap { $0 }.joined(separator: " ")
            let email = fields["email"].flatMap { $0.contains("@") ? $0 : nil }
            return QRZEntry(callsign: fields["call"] ?? call, name: name, email: email)
        }
        throw Failure.message("QRZ.com didn't accept the login.")
    }

    private func session() async throws -> String {
        if let sessionKey { return sessionKey }
        guard let login = QRZAccount.login else { throw Failure.notConfigured }
        let user = login.username, password = login.password
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let fields = try await request(["username": user, "password": password, "agent": "APRSERJi-\(version)"])
        guard let key = fields["Key"], !key.isEmpty else {
            throw Failure.message("QRZ.com: \(fields["Error"] ?? "login failed")")
        }
        sessionKey = key
        return key
    }

    private func request(_ items: [String: String]) async throws -> [String: String] {
        var components = URLComponents(url: Self.endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = items.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        // A + or & in a password must reach QRZ.com as itself.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: components.url!, timeoutInterval: 15)
        request.setValue("APRSERJi (KC9KKO, github.com/jpwatters/APRSERJi)", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: request)
        return QRZFields.parse(data)
    }
}

/** Flattens QRZ.com's XML reply into element name → text (the last one wins; the reply has no repeats we use). */
final class QRZFields: NSObject, XMLParserDelegate {
    private var fields: [String: String] = [:]
    private var text = ""

    static func parse(_ data: Data) -> [String: String] {
        let reader = QRZFields()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        return reader.fields
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { fields[elementName] = value }
        text = ""
    }
}
