import AprsCore
import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct LegacyStationProfile {
    let callsign: String
    let passcode: String
    let endpoint: (host: String, port: Int)?
    let coordinates: (latitude: Double, longitude: Double, altitude: Double?)?
    /** Messaging (Enable sending) was on in a saved APRSERJi station profile; its passcode stays in settings.toml. */
    var messaging = false

    enum ImportError: LocalizedError {
        case file, callsign, endpoint, passcode

        var errorDescription: String? {
            switch self {
            case .file: return "Choose an APRSIS32 configuration XML file under 32 MB."
            case .callsign: return "The file has no valid station callsign."
            case .endpoint: return "The file’s APRS-IS server or port is invalid."
            case .passcode: return "The file’s APRS-IS passcode is invalid."
            }
        }
    }

    static func read(_ url: URL) throws -> Self {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let limit = 32 * 1024 * 1024
        guard let data = try handle.read(upToCount: limit + 1), (1...limit).contains(data.count),
              let xml = String(data: data, encoding: .utf8),
              !xml.localizedCaseInsensitiveContains("<!DOCTYPE") else { throw ImportError.file }

        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        guard parser.parse(), reader.root == "APRSISCE" else { throw ImportError.file }
        let fields = reader.fields
        let call = normalizedCallsign(fields["CallSign"] ?? "")
        guard AprsProtocol.shared.validCallsign(value: call) else { throw ImportError.callsign }

        let password = fields["Password"] ?? ""
        let receiveOnly = password.isEmpty || password == "-1" || fields["APRSIS.XmitEnabled"] == "0"
        guard receiveOnly || (1...5).contains(password.utf8.count)
            && password.utf8.allSatisfy({ (48...57).contains($0) }) else { throw ImportError.passcode }

        var endpoint: (String, Int)?
        if let field = fields["APRSISPort"], !field.isEmpty {
            let server = field.hasPrefix("@") ? String(field.dropFirst()) : field
            guard let url = URLComponents(string: "http://" + server),
                  let host = url.host, !host.isEmpty, url.user == nil, url.password == nil, url.path.isEmpty,
                  url.query == nil, url.fragment == nil, (1...65535).contains(url.port ?? 14580) else {
                throw ImportError.endpoint
            }
            endpoint = (host.trimmingCharacters(in: CharacterSet(charactersIn: "[]")), url.port ?? 14580)
        }

        var coordinates: (Double, Double, Double?)?
        if let latitude = Double(fields["Latitude"] ?? ""), (-90...90).contains(latitude),
           let longitude = Double(fields["Longitude"] ?? ""), (-180...180).contains(longitude) {
            let altitude = Double(fields["Altitude"] ?? "")
            coordinates = (latitude, longitude, altitude.flatMap { $0.isFinite ? $0 : nil })
        }
        var profile = Self(callsign: call, passcode: receiveOnly ? "" : password, endpoint: endpoint, coordinates: coordinates)
        profile.messaging = fields["APRSERJi.Messaging"] == "1"
        return profile
    }

    /**
     An APRSERJi station profile: the callsign, APRS-IS server and fixed position in APRSIS32's configuration
     format (an APRSISCE document), which this app and APRSIS32 both read. The passcode is never written: it
     stays in settings.toml, and the file only notes whether messaging was on (APRSERJi.Messaging).
     */
    static func xml(callsign: String, host: String, port: Int, messaging: Bool,
                    coordinates: (latitude: Double, longitude: Double, altitude: Double?)?) -> Data {
        func esc(_ text: String) -> String {
            text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
        }
        var lines = ["<?xml version=\"1.0\" encoding=\"UTF-8\"?>",
                     "<!-- APRSERJi station profile, saved \(ISO8601DateFormatter().string(from: Date())) -->",
                     "<APRSISCE>",
                     "<CallSign>\(esc(callsign))</CallSign>",
                     "<Password>-1</Password>",
                     "<APRSERJi.Messaging>\(messaging ? 1 : 0)</APRSERJi.Messaging>"]
        if !host.isEmpty {
            let shown = host.contains(":") ? "[\(host)]" : host
            lines.append("<APRSISPort>\(esc(shown)):\(port)</APRSISPort>")
        }
        if let c = coordinates {
            lines.append("<Latitude>\(String(format: "%.6f", c.latitude))</Latitude>")
            lines.append("<Longitude>\(String(format: "%.6f", c.longitude))</Longitude>")
            if let altitude = c.altitude, altitude.isFinite { lines.append("<Altitude>\(altitude)</Altitude>") }
        }
        lines.append("</APRSISCE>")
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var root = ""
        var fields: [String: String] = [:]
        private let names: Set<String> = ["CallSign", "Password", "APRSIS.XmitEnabled", "APRSISPort", "Latitude", "Longitude",
                                          "Altitude", "APRSERJi.Messaging"]
        private var depth = 0
        private var value = ""

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String]) {
            depth += 1
            if depth == 1 { root = name }
            if depth == 2 { value = "" }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if depth == 2, value.utf8.count <= 1024 { value += String(string.prefix(1025)) }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if depth == 2, names.contains(name), fields[name] == nil, value.utf8.count <= 1024 {
                fields[name] = value.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            depth -= 1
        }
    }
}

/** The station profile file handed to the save panel. */
struct StationProfileFile: FileDocument {
    static var readableContentTypes: [UTType] { [.xml] }
    var data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
