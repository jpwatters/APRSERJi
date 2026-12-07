import CryptoKit
import Foundation

@MainActor
enum PortableSettingsDisk {
    private static let fingerprintKey = "portableSettingsFingerprint"
    private static var scheduled: Task<Void, Never>?

    private static func file() throws -> URL {
        let folder = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: true)
            .appendingPathComponent(Tour.enabled ? "APRSERJi-Tour" : "APRSERJi", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("settings.toml")
    }

    private static func read() throws -> Data? {
        let url = try file()
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: PortableSettings.maximumBytes + 1),
              data.count <= PortableSettings.maximumBytes else { throw PortableSettings.Problem.file }
        return data
    }

    private static func fingerprint(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func load(for callsign: String) -> String? {
        guard !callsign.isEmpty else { return nil }
        let existing: Data?
        do { existing = try read() }
        catch { return nil }
        if let existing, let text = String(data: existing, encoding: .utf8),
           let entry = try? PortableSettings.storedCredential(in: text),
           PasscodeKeychain.baseCallsign(entry.callsign) == PasscodeKeychain.baseCallsign(callsign) {
            return entry.passcode
        }
        guard existing == nil, let previous = PasscodeKeychain.load(for: callsign),
              PortableSettings.validPasscode(previous) else { return nil }
        do {
            try save(passcode: previous)
            return previous
        } catch { return nil }
    }

    static func snapshot(passcode: String?) throws -> String {
        let defaults = UserDefaults.standard
        let basic = try PortableSettings.export(from: defaults, passcode: passcode)
        let collections = try PortableCollections.write(basic, defaults: defaults)
        return try PortablePortSettings.write(into: collections, ports: PortStore.load(defaults))
    }

    static func save(passcode: String?, replacing: Bool = false) throws {
        if let passcode, !PortableSettings.validPasscode(passcode) { throw PortableSettings.Problem.field("aprs.passcode") }
        let text = try snapshot(passcode: passcode)
        let data = Data(text.utf8)
        guard data.count <= PortableSettings.maximumBytes else { throw PortableSettings.Problem.file }
        let url = try file()
        let hash = fingerprint(data)
        let previous = replacing ? nil : try read()
        if let previous {
            guard let text = String(data: previous, encoding: .utf8) else { throw PortableSettings.Problem.file }
            _ = try PortableSettings.storedCredential(in: text)
        }
        if previous != data {
            try data.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
        if UserDefaults.standard.string(forKey: fingerprintKey) != hash {
            UserDefaults.standard.set(hash, forKey: fingerprintKey)
        }
    }

    static func saveCurrent() throws {
        let account = normalizedCallsign(UserDefaults.standard.string(forKey: "callsign") ?? "")
        try save(passcode: load(for: account))
    }

    static func scheduleSave() {
        scheduled?.cancel()
        scheduled = Task {
            do { try await Task.sleep(for: .milliseconds(400)) }
            catch { return }
            try? saveCurrent()
        }
    }

    /// Load a file placed in Application Support before launch. The fingerprint lets us
    /// distinguish external replacement from our own snapshot of the current preferences.
    static func loadExternalFile() throws {
        guard !Tour.enabled, let data = try read(),
              fingerprint(data) != UserDefaults.standard.string(forKey: fingerprintKey) else { return }
        guard let text = String(data: data, encoding: .utf8) else { throw PortableSettings.Problem.file }
        let imported = try PortableSettings.load(text)
        let ports = try PortablePortSettings.read(from: imported.template)
        let collections = try PortableCollections.read(imported.template)
        imported.apply(to: .standard)
        PortablePortSettings.apply(ports)
        collections.apply()
        try save(passcode: imported.passcode, replacing: true)
    }
}
