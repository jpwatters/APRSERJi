import Foundation

enum StationProfileExport {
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
}
