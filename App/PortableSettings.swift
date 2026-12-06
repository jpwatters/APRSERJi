import Foundation
import TOMLKit

/// The interchange file is a snapshot. Apple preferences remain in their existing stores.
enum PortableSettings {
    static let maximumBytes = 2 * 1024 * 1024
    static let importedBeaconKey = "portableImportedBeaconEnabled"
    private static let templateKey = "portableTOMLTemplate"

    struct Import {
        let values: [String: Any]
        let passcode: String?
        let template: String

        func apply(to defaults: UserDefaults) {
            for (key, value) in values { defaults.set(value, forKey: key) }
            defaults.set(template, forKey: PortableSettings.templateKey)
        }
    }

    enum Problem: LocalizedError {
        case file, syntax, field(String)

        var errorDescription: String? {
            switch self {
            case .file: return "Choose a UTF-8 settings.toml file of up to 2 MB."
            case .syntax: return "The file is not valid TOML."
            case .field(let key): return "Check the value of \(key) in settings.toml."
            }
        }
    }

    private struct Field {
        let section: String
        let key: String
        let preference: String
        let fallback: TOMLValueConvertible
        let accepts: (TOMLValueConvertible) -> Bool

        init(_ section: String, _ key: String, _ preference: String,
             _ fallback: TOMLValueConvertible, accepts: ((TOMLValueConvertible) -> Bool)? = nil) {
            self.section = section
            self.key = key
            self.preference = preference
            self.fallback = fallback
            self.accepts = accepts ?? { $0.type == fallback.type }
        }

        func decode(_ value: TOMLValueConvertible) throws -> Any {
            guard accepts(value) else { throw Problem.field(section + "." + key) }
            switch fallback.type {
            case .bool: return value.bool!
            case .int: return value.int!
            case .double: return PortableSettings.number(value)!
            case .string: return value.string!
            default: preconditionFailure("Unsupported preference mapping")
            }
        }

        func encode(_ defaults: UserDefaults) -> TOMLValueConvertible {
            guard let object = defaults.object(forKey: preference) else { return fallback }
            let stored: TOMLValueConvertible?
            switch fallback.type {
            case .bool: stored = object as? Bool
            case .int: stored = object as? Int
            case .double: stored = object as? Double
            case .string: stored = object as? String
            default: stored = nil
            }
            return stored.flatMap { accepts($0) ? $0 : nil } ?? fallback
        }
    }

    private static func integer(_ range: ClosedRange<Int>) -> (TOMLValueConvertible) -> Bool {
        { $0.int.map(range.contains) ?? false }
    }

    private static func number(_ value: TOMLValueConvertible) -> Double? {
        value.double ?? value.int.map(Double.init)
    }

    private static func decimal(_ range: ClosedRange<Double>) -> (TOMLValueConvertible) -> Bool {
        { number($0).map(range.contains) ?? false }
    }

    private static let mapSources = [
        "pdeffenb": "http://pdeffenb.homeip.net:82/raster/light/{z}/{x}/{y}.png",
        "OpenStreetMap": "https://tile.openstreetmap.org/{z}/{x}/{y}.png"
    ]

    private static let fields: [Field] = [
        Field("aprs", "callsign", "callsign", "", accepts: {
            $0.string.map { $0.isEmpty || $0.range(of: #"^[A-Z0-9]{3,6}(-[1-9A-Z][0-9A-Z]?)?$"#, options: .regularExpression) != nil && $0.count <= 9 } ?? false
        }),
        Field("aprs", "server", "server", "rotate.aprs2.net", accepts: {
            $0.string.map { host in
                (1...253).contains(host.utf8.count) && host.utf8.allSatisfy {
                    (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [45, 46, 58].contains($0)
                }
            } ?? false
        }),
        Field("map", "latitude", "mapLatitude", 42.36, accepts: decimal(-90...90)),
        Field("map", "longitude", "mapLongitude", -71.06, accepts: decimal(-180...180)),
        Field("map", "online_enabled", "mapOnlineEnabled", true),
        Field("map", "attribution", "customTileAttribution", "Map tiles"),
        Field("map", "attribution_url", "customTileAttributionURL", "https://www.openstreetmap.org/copyright"),
        Field("offline", "enabled", "offlineTilesOnly", false),
        Field("offline", "maximum_tiles", "offlineTileLimit", 5000, accepts: integer(1...Int.max)),
        Field("connectivity", "failover", "portableServerFailover", false),
        Field("status", "enabled", "statusEnabled", false),
        Field("messaging", "auto_reply", "autoReplyEnabled", false),
        Field("messaging", "reply_minutes", "autoReplyMinutes", 30, accepts: integer(1...1440)),
        Field("messaging", "reply_text", "autoReplyText", "Away from keyboard"),
        Field("telemetry", "enabled", "telemetryEnabled", false),
        Field("telemetry", "title", "telemetryTitle", "APRSERJi"),
        Field("weatherstation", "enabled", "wxBeaconEnabled", false),
        Field("weatherstation", "object", "wxObjectName", ""),
        Field("logging", "retention_days", "trackLogDays", 30, accepts: integer(1...3650)),
        Field("status", "grid", "statusGrid", false),
        Field("status", "text", "statusText", ""),
        Field("beacon", "smart_fast_seconds", "smartFastSeconds", 180, accepts: integer(1...86400)),
        Field("beacon", "smart_turn_seconds", "smartTurnSeconds", 15, accepts: integer(1...86400)),
        Field("beacon", "smart_turn_slope", "smartTurnSlope", 255.0, accepts: decimal(0...10000)),
        Field("beacon", "heading_degrees", "geniusHeading", 30.0, accepts: decimal(0...360)),
        Field("beacon", "forecast_error_meters", "geniusForecastMeters", 160.9344, accepts: decimal(0...1000000)),
        Field("beacon", "distance_meters", "geniusDistanceMeters", 1609.344, accepts: decimal(0...1000000)),
        Field("beacon", "status_tag", "beaconMicEStatus", ""),
        Field("display", "trails", "layerTracks", true),
        Field("display", "maximum_age_minutes", "viewMaxAgeMinutes", 30, accepts: integer(1...1440)),
        Field("display", "cleared_before_millis", "stationDisplayClearedAtMillis", 0, accepts: integer(0...Int.max)),
        Field("tactical", "dead_reckoning", "layerDeadReckoning", true),
        Field("tactical", "paths", "layerPathsRF", false),
        Field("alerts", "messages", "notifyMessages", true),
        Field("weather", "enabled", "nwsEnabled", true),
        Field("groups", "keepalive", "ansrvrKeepalive", true),
        Field("beacon", "enabled", "beaconEnabled", false),
        Field("beacon", "compressed", "beaconCompressed", false),
        Field("beacon", "mic_e", "beaconMicE", false),
        Field("beacon", "course_speed", "beaconCourseSpeed", true),
        Field("beacon", "altitude", "beaconAltitude", true),
        Field("beacon", "precision", "beaconPrecision", 0, accepts: {
            $0.int.map { [-4, -3, -2, -1, 0, 1, 2, 4].contains($0) } ?? false
        }),
        Field("beacon", "timestamp", "beaconTimestamp", "none", accepts: {
            $0.string.map { ["none", "hms", "dhm"].contains($0) } ?? false
        }),
        Field("offline", "maximum_megabytes", "tileBudgetMB", 1024, accepts: integer(16...Int.max)),
        Field("aprserji", "range_gps_miles", "rangeGPSMiles", 500, accepts: integer(1...1000)),
        Field("aprserji", "range_last_fix_miles", "rangeLastFixMiles", 500, accepts: integer(1...1000)),
        Field("aprserji", "range_center_miles", "rangeCenterMiles", 500, accepts: integer(1...1000)),
        Field("aprserji", "restore_station_minutes", "restoreStationMinutes", 60, accepts: integer(0...1440)),
        Field("aprserji", "backup_servers", "backupServers", ""),
        Field("aprserji", "enable_sending", "enableSending", false),
        Field("aprserji", "watch_list", "viewWatchList", ""),
        Field("aprserji", "labels", "layerLabels", "Callsign", accepts: {
            $0.string.map { ["No labels", "Callsign", "Callsign and details"].contains($0) } ?? false
        }),
        Field("aprserji", "track_logging", "trackLogEnabled", false),
        Field("aprserji", "track_own_position", "trackLogOwn", true),
        Field("aprserji", "track_calls", "trackLogCalls", ""),
        Field("aprserji", "regional_feed_enabled", "regionalFeedEnabled", false),
        Field("aprserji", "regional_feed_endpoint", "regionalFeedEndpoint", ""),
        Field("aprserji", "regional_feed_filter", "regionalFeedFilter", "")
    ]

    static func validTileTemplate(_ text: String) -> Bool {
        guard text.utf8.count <= 4096, ["{x}", "{y}", "{z}"].allSatisfy(text.contains) else { return false }
        let sample = text.replacingOccurrences(of: "{x}", with: "1")
            .replacingOccurrences(of: "{y}", with: "1").replacingOccurrences(of: "{z}", with: "1")
        guard let url = URLComponents(string: sample), let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil else { return false }
        return url.scheme == "https" || url.scheme == "http"
    }

    private static func parse(_ text: String) throws -> TOMLTable {
        guard text.utf8.count <= maximumBytes, !text.utf8.contains(0) else { throw Problem.file }
        do { return try TOMLTable(string: text) }
        catch { throw Problem.syntax }
    }

    private static func section(_ root: TOMLTable, _ key: String) throws -> TOMLTable {
        guard let value = root[key] else { return TOMLTable() }
        guard let table = value.table else { throw Problem.field(key) }
        return table
    }

    private static func read<T>(_ table: TOMLTable, _ key: String, _ field: String,
                                decode: (TOMLValueConvertible) -> T?) throws -> T? {
        guard let value = table[key] else { return nil }
        guard let result = decode(value) else { throw Problem.field(field) }
        return result
    }

    static func load(_ text: String) throws -> Import {
        let root = try parse(text)
        var values: [String: Any] = [:]
        for field in fields {
            if let entry = try section(root, field.section)[field.key] {
                values[field.preference] = try field.decode(entry)
            }
        }
        if values["beaconEnabled"] == nil { values[importedBeaconKey] = false }
        if let timestamp = values["stationDisplayClearedAtMillis"] as? Int {
            values["stationDisplayClearedAtMillis"] = Double(timestamp)
        }

        let aprs = try section(root, "aprs")
        let port = try read(aprs, "port", "aprs.port") { $0.int.flatMap { (1...65535).contains($0) ? $0 : nil } }
        if let port { values["port"] = String(port) }
        let autoConnect = try read(aprs, "connect_on_startup", "aprs.connect_on_startup") { $0.bool }
        if let autoConnect { values["aprsISDeliberatelyDisconnected"] = !autoConnect }
        let radius = try read(aprs, "radius_km", "aprs.radius_km") { $0.int.flatMap { (1...500).contains($0) ? $0 : nil } }
        if let radius {
            let appleMiles = values["rangeCenterMiles"] as? Int
            if appleMiles.map(desktopRadius) != radius {
                values["rangeCenterMiles"] = max(1, Int((Double(radius) / 1.609344).rounded()))
            }
        }
        let credential = try read(aprs, "passcode", "aprs.passcode") { $0.string }
        let passcode = credential.flatMap { $0.isEmpty || $0 == "-1" ? nil : $0 }
        if let passcode, !validPasscode(passcode) { throw Problem.field("aprs.passcode") }
        if credential != nil, values["enableSending"] == nil { values["enableSending"] = passcode != nil }
        if let enabled = values.removeValue(forKey: "beaconEnabled") as? Bool {
            values[importedBeaconKey] = enabled
            values["beaconEnabled"] = false
        } else {
            values["beaconEnabled"] = false
        }
        aprs["passcode"] = ""
        if root["aprs"] == nil { root["aprs"] = aprs }

        let display = try section(root, "display")
        if let units = try read(display, "units", "display.units", decode: { $0.string }) {
            guard ["imperial", "metric"].contains(units) else { throw Problem.field("display.units") }
            values["useMetric"] = units == "metric"
        }
        if let sort = try read(display, "sort", "display.sort", decode: { $0.string }) {
            guard let label = sorts[sort] else { throw Problem.field("display.sort") }
            values["stationSort"] = label
        }
        if let shown = try read(display, "restore_stations", "display.restore_stations", decode: { $0.bool }),
           !shown || values["restoreStationMinutes"] == nil {
            values["restoreStationMinutes"] = shown ? (values["viewMaxAgeMinutes"] as? Int ?? 60) : 0
        }

        let map = try section(root, "map")
        if let url = try read(map, "tile_url", "map.tile_url", decode: { $0.string }), !url.isEmpty {
            guard validTileTemplate(url) else { throw Problem.field("map.tile_url") }
            if let preset = mapSources.first(where: { $0.value == url }) {
                values["tilePreset"] = preset.key
            } else {
                values["tilePreset"] = "Custom"
                values["customTileURL"] = url
            }
        }

        let position = try section(root, "position")
        for (key, preference, range) in positionNumbers {
            if let value = try read(position, key, "position." + key, decode: number) {
                guard range.contains(value) else { throw Problem.field("position." + key) }
                values[preference] = String(value)
            }
        }

        let beacon = try section(root, "beacon")
        let table = try read(beacon, "symbol_table", "beacon.symbol_table", decode: { $0.string })
        let symbol = try read(beacon, "symbol", "beacon.symbol", decode: { $0.string })
        if let table, let symbol {
            guard validSymbol(table + symbol) else { throw Problem.field("beacon.symbol") }
            values["beaconSymbol"] = table + symbol
        }

        let groups = try section(root, "groups")
        if let names = try read(groups, "names", "groups.names", decode: stringArray) {
            guard names.allSatisfy({ $0.range(of: #"^[A-Za-z0-9_-]{1,20}$"#, options: .regularExpression) != nil }) else {
                throw Problem.field("groups.names")
            }
            values["ansrvrGroups"] = names.joined(separator: ",")
        }

        // A copied desktop configuration can carry live beacon and route settings. A copied
        // fixed position is only selected if the desktop explicitly confirmed it.
        if position["source"]?.string == "fixed", position["fixed_confirmed"]?.bool == true,
           values["beaconLatitude"] != nil, values["beaconLongitude"] != nil {
            values["beaconSource"] = "Fixed position"
        } else if position["source"] != nil {
            values["beaconSource"] = "GPS"
        }
        if let seconds = try read(try section(root, "status"), "interval_seconds", "status.interval_seconds", decode: { $0.int }),
           (60...86400).contains(seconds) {
            values["statusMinutes"] = max(1, seconds / 60)
        }
        if let radar = try read(try section(root, "weather"), "radar_enabled", "weather.radar_enabled", decode: { $0.bool }) {
            values["radarOpacity"] = radar ? min(0.9, max(0, number((try section(root, "weather"))["radar_opacity"] ?? 0.5) ?? 0.5)) : 0
        }
        if let comments = try read(beacon, "comments", "beacon.comments", decode: stringArray) {
            let index = beacon["selected_comment"]?.int ?? 0
            values["beaconComment"] = beacon["comment_enabled"]?.bool == false || !comments.indices.contains(index) ? "" : comments[index]
        }
        if let smart = beacon["smart"]?.bool {
            values["beaconMode"] = smart ? "SmartBeaconing" : (beacon["time_only"]?.bool == true ? "Fixed interval" : "GeniusBeaconing")
        }
        if let seconds = beacon["maximum_seconds"]?.int, (60...86400).contains(seconds) {
            values["smartSlowSeconds"] = seconds
            values["geniusMaxMinutes"] = seconds / 60
            values["beaconMinutes"] = seconds / 60
        }
        if let seconds = beacon["minimum_seconds"]?.int, (1...86400).contains(seconds) {
            values["smartMinSeconds"] = seconds
            values["geniusMinSeconds"] = seconds
        }
        for (key, preference) in [("smart_slow_knots", "smartSlowMph"), ("smart_fast_knots", "smartFastMph")] {
            if let knots = beacon[key].flatMap(number), (0...1000).contains(knots) {
                values[preference] = knots * 1.150779
            }
        }
        for (sectionName, key, preference) in [
            ("telemetry", "interval_seconds", "telemetryMinutes"),
            ("weatherstation", "interval_seconds", "wxBeaconMinutes")
        ] {
            if let seconds = try section(root, sectionName)[key]?.int, (60...86400).contains(seconds) {
                values[preference] = seconds / 60
            }
        }
        for (sectionName, internet, radio) in [("telemetry", "telemetryIS", "telemetryRF"),
                                               ("weatherstation", "wxIS", "wxRF")] {
            if let route = try section(root, sectionName)["route"]?.string, ["is", "rf", "both"].contains(route) {
                values[internet] = route != "rf"
                values[radio] = route != "is"
            }
        }
        let station = try section(root, "weatherstation")
        if station["source"]?.string == "file", let path = station["file"]?.string {
            values["wxFilePath"] = path
            values["wxSource"] = "File (wxnow.txt or JSON)"
        }
        let logging = try section(root, "logging")
        if logging["csv"] != nil || logging["gpx"] != nil {
            let csv = logging["csv"]?.bool ?? false
            let gpx = logging["gpx"]?.bool ?? true
            values["trackLogCSV"] = csv
            values["trackLogGPX"] = gpx
            values["trackLogEnabled"] = csv || gpx
        }
        if let calls = logging["calls"].flatMap(stringArray) {
            let ownCall = values["callsign"] as? String ?? ""
            values["trackLogCalls"] = calls.filter { $0 != ownCall }.joined(separator: ",")
            values["trackLogOwn"] = calls.isEmpty || calls.contains(ownCall) || calls.contains("*")
        }
        return Import(values: values, passcode: passcode, template: root.convert())
    }

    private static let sorts = ["distance": "Distance", "recent": "Last heard", "callsign": "Callsign"]
    private static let positionNumbers: [(String, String, ClosedRange<Double>)] = [
        ("latitude", "beaconLatitude", -90...90),
        ("longitude", "beaconLongitude", -180...180),
        ("altitude_meters", "fixedAltitudeMeters", -10000...100000)
    ]

    private static func validSymbol(_ value: String) -> Bool {
        value.utf8.count == 2 && value.utf8.allSatisfy { (33...126).contains($0) }
    }

    private static func desktopRadius(_ miles: Int) -> Int {
        min(500, Int((Double(min(1000, max(1, miles))) * 1.609344).rounded()))
    }

    static func storedCredential(in text: String) throws -> (callsign: String, passcode: String?) {
        let table = try section(parse(text), "aprs")
        let code = table["passcode"]?.string
        return (table["callsign"]?.string ?? "", code.flatMap { validPasscode($0) ? $0 : nil })
    }

    static func validPasscode(_ value: String) -> Bool {
        (1...5).contains(value.utf8.count) && value.utf8.allSatisfy { (48...57).contains($0) }
    }

    private static func stringArray(_ value: TOMLValueConvertible) -> [String]? {
        guard let array = value.array else { return nil }
        let result = array.compactMap(\.string)
        return result.count == array.count ? result : nil
    }

    static func export(from defaults: UserDefaults, passcode: String? = nil) throws -> String {
        let root = try parse(defaults.string(forKey: templateKey) ?? "")
        for field in fields {
            let table = try section(root, field.section)
            // Lack of an Apple override preserves the source document, including optional desktop defaults.
            if defaults.object(forKey: field.preference) != nil || table[field.key] == nil {
                if field.preference == "beaconEnabled",
                   let imported = defaults.object(forKey: importedBeaconKey) as? Bool,
                   !defaults.bool(forKey: "beaconEnabled"), table[field.key] != nil {
                    table[field.key] = imported
                } else {
                    table[field.key] = field.encode(defaults)
                }
                if root[field.section] == nil { root[field.section] = table }
            }
        }
        let aprs = try section(root, "aprs")
        let port = Int(defaults.string(forKey: "port") ?? "") ?? 14580
        aprs["port"] = (1...65535).contains(port) ? port : 14580
        aprs["passcode"] = passcode.flatMap { validPasscode($0) ? $0 : nil } ?? "-1"
        aprs["connect_on_startup"] = !defaults.bool(forKey: "aprsISDeliberatelyDisconnected")
        let miles = defaults.object(forKey: "rangeCenterMiles") as? Int ?? 500
        let kilometers = desktopRadius(miles)
        if let original = aprs["radius_km"]?.int,
           (1...500).contains(original), max(1, Int((Double(original) / 1.609344).rounded())) == miles {
            aprs["radius_km"] = original
        } else {
            aprs["radius_km"] = kilometers
        }
        if root["aprs"] == nil { root["aprs"] = aprs }

        let display = try section(root, "display")
        display["units"] = defaults.bool(forKey: "useMetric") ? "metric" : "imperial"
        display["sort"] = sorts.first(where: { $0.value == defaults.string(forKey: "stationSort") })?.key ?? "distance"
        display["restore_stations"] = (defaults.object(forKey: "restoreStationMinutes") as? Int ?? 60) > 0
        let cleared = defaults.double(forKey: "stationDisplayClearedAtMillis")
        display["cleared_before_millis"] = cleared.isFinite && cleared >= 0 && cleared < Double(Int.max) ? Int(cleared) : 0
        if root["display"] == nil { root["display"] = display }

        let map = try section(root, "map")
        let selected = defaults.string(forKey: "tilePreset") ?? "pdeffenb"
        if selected == "Custom", let custom = defaults.string(forKey: "customTileURL"), validTileTemplate(custom) {
            map["tile_url"] = custom
        } else {
            map["tile_url"] = mapSources[selected] ?? mapSources["pdeffenb"]!
        }
        if root["map"] == nil { root["map"] = map }

        let position = try section(root, "position")
        var fixedCoordinates = 0
        for (key, preference, range) in positionNumbers {
            if let value = Double(defaults.string(forKey: preference) ?? ""), range.contains(value) {
                position[key] = value
                if key != "altitude_meters" { fixedCoordinates += 1 }
            }
        }
        if defaults.string(forKey: "beaconSource") == "Fixed position", fixedCoordinates == 2 {
            position["source"] = "fixed"
            position["fixed_confirmed"] = true
        } else if position["source"]?.string ?? "fixed" == "fixed" {
            position["fixed_confirmed"] = false
        }
        if root["position"] == nil { root["position"] = position }

        let beacon = try section(root, "beacon")
        if let symbol = defaults.string(forKey: "beaconSymbol"), validSymbol(symbol) {
            beacon["symbol_table"] = String(symbol.prefix(1))
            beacon["symbol"] = String(symbol.suffix(1))
        }
        if let mode = defaults.string(forKey: "beaconMode") {
            beacon["smart"] = mode == "SmartBeaconing"
            beacon["time_only"] = mode == "Fixed interval"
            let intervalKey = mode == "Fixed interval" ? "beaconMinutes" : "geniusMaxMinutes"
            let maximum = mode == "SmartBeaconing"
                ? defaults.object(forKey: "smartSlowSeconds") as? Int ?? 1800
                : min(1440, max(1, defaults.object(forKey: intervalKey) as? Int ?? 30)) * 60
            beacon["maximum_seconds"] = maximum
            let minimumKey = mode == "SmartBeaconing" ? "smartMinSeconds" : "geniusMinSeconds"
            beacon["minimum_seconds"] = min(maximum, max(1, defaults.object(forKey: minimumKey) as? Int ?? 30))
        }
        if let comment = defaults.string(forKey: "beaconComment") {
            let index = max(0, beacon["selected_comment"]?.int ?? 0)
            var comments = beacon["comments"].flatMap(stringArray) ?? []
            if comments.indices.contains(index) { comments[index] = comment }
            else { comments.append(comment); beacon["selected_comment"] = comments.count - 1 }
            beacon["comments"] = TOMLArray(comments.map { $0 as TOMLValueConvertible })
            beacon["comment_enabled"] = !comment.isEmpty
        }
        for (key, preference) in [("smart_slow_knots", "smartSlowMph"), ("smart_fast_knots", "smartFastMph")] {
            if let mph = defaults.object(forKey: preference) as? Double { beacon[key] = mph / 1.150779 }
        }
        if root["beacon"] == nil { root["beacon"] = beacon }

        let weather = try section(root, "weather")
        if let radar = defaults.object(forKey: "radarOpacity") as? Double {
            weather["radar_enabled"] = radar > 0
            weather["radar_opacity"] = min(1, max(0, radar))
            if radar > 0, (weather["radar_url"]?.string ?? "").isEmpty {
                weather["radar_url"] = "https://mesonet.agron.iastate.edu/cache/tile.py/1.0.0/nexrad-n0q-900913/{z}/{x}/{y}.png"
            }
        }
        if root["weather"] == nil { root["weather"] = weather }
        if let minutes = defaults.object(forKey: "statusMinutes") as? Int {
            let status = try section(root, "status")
            status["interval_seconds"] = min(1440, max(1, minutes)) * 60
            if root["status"] == nil { root["status"] = status }
        }

        let groups = try section(root, "groups")
        let names = (defaults.string(forKey: "ansrvrGroups") ?? "").split(separator: ",").map(String.init)
        groups["names"] = TOMLArray(names.map { $0 as TOMLValueConvertible })
        if root["groups"] == nil { root["groups"] = groups }
        for (sectionName, preference, internet, radio) in [
            ("telemetry", "telemetryMinutes", "telemetryIS", "telemetryRF"),
            ("weatherstation", "wxBeaconMinutes", "wxIS", "wxRF")
        ] {
            let table = try section(root, sectionName)
            if let minutes = defaults.object(forKey: preference) as? Int {
                table["interval_seconds"] = min(1440, max(1, minutes)) * 60
            }
            let useInternet = defaults.object(forKey: internet) as? Bool ?? true
            let useRadio = defaults.bool(forKey: radio)
            if defaults.object(forKey: internet) != nil || defaults.object(forKey: radio) != nil {
                if useInternet || useRadio { table["route"] = useInternet ? (useRadio ? "both" : "is") : "rf" }
            }
            if sectionName == "weatherstation", defaults.string(forKey: "wxSource") == "File (wxnow.txt or JSON)",
               let path = defaults.string(forKey: "wxFilePath"), !path.isEmpty {
                table["source"] = "file"
                table["file"] = path
            }
            if root[sectionName] == nil { root[sectionName] = table }
        }
        let logging = try section(root, "logging")
        if defaults.object(forKey: "trackLogEnabled") != nil {
            let enabled = defaults.bool(forKey: "trackLogEnabled")
            logging["csv"] = enabled && (defaults.object(forKey: "trackLogCSV") as? Bool ?? true)
            logging["gpx"] = enabled && (defaults.object(forKey: "trackLogGPX") as? Bool ?? true)
        }
        if let names = defaults.string(forKey: "trackLogCalls") {
            var calls = names.split { $0 == "," || $0.isWhitespace }.map(String.init)
                .filter { (1...9).contains($0.count) && !$0.contains("/") && !$0.contains("\\") }
            let ownCall = defaults.string(forKey: "callsign") ?? ""
            if !calls.isEmpty, defaults.bool(forKey: "trackLogOwn"), !ownCall.isEmpty, !calls.contains(ownCall) {
                calls.append(ownCall)
            }
            logging["calls"] = TOMLArray(calls.map { $0 as TOMLValueConvertible })
        }
        if root["logging"] == nil { root["logging"] = logging }
        return root.convert() + "\n"
    }
}
