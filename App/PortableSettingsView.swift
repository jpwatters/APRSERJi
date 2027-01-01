import SwiftUI
import TOMLKit
import UniformTypeIdentifiers

#if !os(tvOS)  // Not part of the Apple TV app (TVApp.swift has its own screens).
private struct PortableSettingsFile: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    let data: Data

    init(_ text: String) { data = Data(text.utf8) }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw PortableSettings.Problem.file }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct PortableSettingsSection: View {
    let disconnected: Bool
    let onImport: (PortableSettings.Import) -> Void
    @State private var importing = false
    @State private var exporting = false

    @State private var exportFile = PortableSettingsFile("")
    @State private var status: String?

    var body: some View {
        Section {
            Button("Import settings.toml…") { importing = true }
                .disabled(!disconnected)

            Button("Export settings.toml…", action: export)
            if let status { Text(status).font(.caption).foregroundStyle(.secondary) }
        } header: {
            Text("Portable settings")
        } footer: {
            Text("Use the file with APRSERJ64. Import while disconnected. Review ports and beaconing before connecting. The passcode is saved and exported in plaintext.")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data], onCompletion: importFile)
        .fileExporter(isPresented: $exporting, document: exportFile, contentType: .data, defaultFilename: "settings.toml") { result in
            exportFile = PortableSettingsFile("")

            if case .success = result { status = "Settings exported." }
            if case .failure = result { status = "Couldn’t export settings.toml." }
        }
    }

    private func importFile(_ result: Result<URL, Error>) {
        guard disconnected else { return }
        do {
            let url = try result.get()
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            guard url.pathExtension.lowercased() == "toml",
                  let data = try handle.read(upToCount: PortableSettings.maximumBytes + 1),
                  data.count <= PortableSettings.maximumBytes,
                  let text = String(data: data, encoding: .utf8) else { throw PortableSettings.Problem.file }
            let imported = try PortableSettings.load(text)
            let ports = try PortablePortSettings.read(from: imported.template)
            let collections = try PortableCollections.read(imported.template)
            onImport(imported)
            PortablePortSettings.apply(ports)
            collections.apply()
            try PortableSettingsDisk.save(passcode: imported.passcode, replacing: true)
            status = "Settings imported. Review connections and beaconing before use."
        } catch let problem as PortableSettings.Problem {
            status = problem.localizedDescription
        } catch {
            status = "Unable to read settings.toml."
        }
    }

    private func export() {
        do {
            let defaults = UserDefaults.standard
            let account = normalizedCallsign(defaults.string(forKey: "callsign") ?? "")
            let passcode = PortableSettingsDisk.load(for: account)
            exportFile = PortableSettingsFile(try PortableSettingsDisk.snapshot(passcode: passcode))
            exporting = true
        } catch {
            status = (error as? PortableSettings.Problem)?.localizedDescription ?? "Unable to prepare settings.toml."
        }
    }
}

struct PortableServerEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var servers: [PortableServerPreset] = SavedList.load(PortableServerPreset.key)

    var body: some View {
        NavigationStack {
            Form {
                ForEach(servers.indices, id: \.self) { index in
                    Section {
                        TextField("Name", text: $servers[index].name)
                        TextField("Host", text: $servers[index].host)
                        TextField("Port", value: $servers[index].port, format: .number.grouping(.never))
                        Button("Remove server", role: .destructive) { servers.remove(at: index) }
                    }
                }
                Button("Add server") { servers.append(.init(name: "", host: "", port: 14580)) }
            }
            .formStyle(.grouped)
            .navigationTitle("APRS-IS server presets")
            .toolbar {
                Button("Cancel") { dismiss() }
                Button("Save") {
                    SavedList.save(servers, PortableServerPreset.key)
                    dismiss()
                }
                .disabled(!servers.allSatisfy(\.valid) || Set(servers.map(\.name)).count != servers.count)
            }
        }
        #if os(macOS)
        .frame(minWidth: 410, minHeight: 330)
        #endif
    }
}

#endif  // shared with the Apple TV app:
enum PortablePortSettings {
    private static let profiles: [String: TncProfile] = [
        "Simply(KISS)": .simplyKiss, "KISS": .kiss, "AGW": .agw, "TEXT": .tnc2,
        "KWD700(KISS)": .kenwood, "AEA PK-88 (KISS)": .pk88
    ]

    private static func entries(_ table: TOMLTable) throws -> [TOMLTable] {
        guard let value = table["ports"] else { return [] }
        guard let array = value.array else { throw PortableSettings.Problem.field("ports") }
        let entries = array.compactMap(\.table)
        guard entries.count == array.count else { throw PortableSettings.Problem.field("ports") }
        return entries
    }

    static func read(from template: String) throws -> [PortSetting] {
        let root = try TOMLTable(string: template)
        var ports: [PortSetting] = []
        for entry in try entries(root) {
            guard entry["transport"]?.string == "tcp",
                  let profile = profiles[entry["protocol"]?.string ?? ""],
                  (entry["agw_user"]?.string ?? "").isEmpty,
                  (entry["agw_password"]?.string ?? "").isEmpty else { continue }
            guard let name = entry["name"]?.string, !name.isEmpty,
                  let endpoint = entry["endpoint"]?.string,
                  let url = URLComponents(string: "tcp://" + endpoint), let host = url.host, !host.isEmpty,
                  url.user == nil, url.password == nil, url.path.isEmpty, url.query == nil, url.fragment == nil,
                  let number = url.port, (1...65535).contains(number) else {
                throw PortableSettings.Problem.field("ports endpoint or name")
            }
            let channel = entry["channel"]?.int ?? 0
            guard (0...15).contains(channel) else { throw PortableSettings.Problem.field("ports.channel") }
            var port = PortSetting()
            port.name = name
            port.host = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            port.port = number
            port.profile = profile
            port.channel = channel
            port.enabled = false
            port.transmit = profile != .tnc2 && (entry["transmit"]?.bool ?? true)
            port.beacons = entry["beacon"]?.bool ?? true
            port.path = entry["beacon_path"]?.string ?? port.path
            port.igateToInternet = entry["rf_to_is"]?.bool ?? false
            port.igateToRadio = entry["is_to_rf"]?.bool ?? false
            port.digipeat = entry["digipeater"]?.bool ?? false
            if let transforms = entry["digi_transforms"]?.array {
                port.transforms = transforms.compactMap(\.string).joined(separator: "\n")
            }
            ports.append(port)
        }
        return ports
    }

    static func apply(_ imported: [PortSetting]) {
        var saved = PortStore.load()
        for port in imported {
            if let index = saved.firstIndex(where: { $0.name == port.name && $0.transport == .tcp }) {
                var existing = saved[index]
                existing.enabled = false
                existing.host = port.host
                existing.port = port.port
                existing.profile = port.profile
                existing.channel = port.channel
                existing.transmit = port.transmit
                existing.beacons = port.beacons
                existing.path = port.path
                existing.igateToInternet = port.igateToInternet
                existing.igateToRadio = port.igateToRadio
                existing.digipeat = port.digipeat
                existing.transforms = port.transforms
                saved[index] = existing
            } else if !saved.contains(where: { $0.name == port.name }) {
                saved.append(port)
            }
        }
        PortStore.save(saved)
    }

    static func write(into text: String, ports: [PortSetting]) throws -> String {
        let root = try TOMLTable(string: text)
        var result = try entries(root)
        for port in ports where port.transport == .tcp {
            guard !port.name.isEmpty, port.name.count <= 64, !port.host.isEmpty, (1...65535).contains(port.port),
                  let profile = profiles.first(where: { $0.value == port.profile })?.key else { continue }
            let old = result.first(where: { $0["name"]?.string == port.name })
            if let old, old["transport"]?.string != "tcp" { continue }
            if let old, profiles[old["protocol"]?.string ?? ""] == nil
                || !(old["agw_user"]?.string ?? "").isEmpty
                || !(old["agw_password"]?.string ?? "").isEmpty { continue }
            let entry = old ?? TOMLTable()
            entry["name"] = port.name
            entry["transport"] = "tcp"
            entry["protocol"] = profile
            let host = port.host.contains(":") && !port.host.hasPrefix("[") ? "[\(port.host)]" : port.host
            entry["endpoint"] = "\(host):\(port.port)"
            entry["channel"] = port.channel
            entry["transmit"] = port.transmit
            entry["beacon"] = port.beacons
            entry["beacon_path"] = port.path
            entry["rf_to_is"] = port.igateToInternet
            entry["is_to_rf"] = port.igateToRadio
            entry["digipeater"] = port.digipeat
            let transforms = port.transforms.components(separatedBy: .newlines).filter { !$0.isEmpty }
            entry["digi_transforms"] = TOMLArray(transforms.map { $0 as TOMLValueConvertible })
            if old == nil {
                entry["enabled"] = port.enabled
                result.append(entry)
            }
        }
        guard result.count <= 32 else { throw PortableSettings.Problem.field("ports (maximum 32)") }
        if root["ports"] != nil || !result.isEmpty {
            root["ports"] = TOMLArray(result.map { $0 as TOMLValueConvertible })
        }
        return root.convert() + "\n"
    }
}
#if !os(tvOS)
#endif
