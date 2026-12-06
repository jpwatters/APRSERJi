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
        if credential != nil { values["enableSending"] = passcode != nil }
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
        if let url = try read(map, "tile_url", "map.tile_url", decode: { $0.string }),
           let preset = mapSources.first(where: { $0.value == url }) {
            values["tilePreset"] = preset.key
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

    private static func validPasscode(_ value: String) -> Bool {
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
        if map["tile_url"] == nil || mapSources.values.contains(map["tile_url"]?.string ?? "") {
            map["tile_url"] = mapSources[defaults.string(forKey: "tilePreset") ?? ""] ?? mapSources["pdeffenb"]!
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
        if root["beacon"] == nil { root["beacon"] = beacon }

        let groups = try section(root, "groups")
        let names = (defaults.string(forKey: "ansrvrGroups") ?? "").split(separator: ",").map(String.init)
        groups["names"] = TOMLArray(names.map { $0 as TOMLValueConvertible })
        if root["groups"] == nil { root["groups"] = groups }
        return root.convert() + "\n"
    }
}
