import Foundation
import TOMLKit

struct PortableServerPreset: Codable, Equatable, Identifiable {
    var name: String
    var host: String
    var port: Int
    var id: String { name }
    var endpoint: String { host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)" }

    static let key = "portableServerPresets"

    var valid: Bool {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, (1...65535).contains(port),
              let address = URLComponents(string: "tcp://" + endpoint),
              address.host != nil, address.user == nil, address.password == nil,
              address.path.isEmpty, address.query == nil, address.fragment == nil else { return false }
        return address.port == port
    }

    static func backups(defaults: UserDefaults = .standard) -> String {
        let legacy = defaults.string(forKey: "backupServers") ?? ""
        guard defaults.data(forKey: key) != nil else { return legacy }
        guard defaults.bool(forKey: "portableServerFailover") else { return "" }
        let presets: [Self] = SavedList.load(key, defaults)
        let host = defaults.string(forKey: "server") ?? ""
        let port = Int(defaults.string(forKey: "port") ?? "")
        return Array(presets.filter { $0.valid && !($0.host == host && $0.port == port) }.prefix(16))
            .map(\.endpoint).joined(separator: ",")
    }
}

enum PortableCollections {
    struct Imported {
        let servers: [PortableServerPreset]?
        let objects: [ObjectSetting]?
        let bulletins: [BulletinSetting]?
        let objectNames: [String: String]

        func apply(to defaults: UserDefaults = .standard) {
            if let servers { SavedList.save(servers, PortableServerPreset.key, defaults) }
            if let bulletins { SavedList.save(bulletins, "scheduledBulletins", defaults) }
            if let objects {
                SavedList.save(objects, "ownObjects", defaults)
                defaults.set(objectNames, forKey: PortableCollections.originalObjectNames)
            }
        }
    }

    private static let originalObjectNames = "portableOriginalObjectNames"

    static func read(_ text: String) throws -> Imported {
        let root = try TOMLTable(string: text)
        let servers = try tables(root["aprs"]?["servers"], field: "aprs.servers")?.map { row in
            let server = PortableServerPreset(name: row["name"]?.string ?? "", host: row["host"]?.string ?? "",
                                              port: row["port"]?.int ?? 0)
            guard server.valid else { throw PortableSettings.Problem.field("aprs.servers") }
            return server
        }
        if let servers, Set(servers.map(\.name)).count != servers.count {
            throw PortableSettings.Problem.field("aprs.servers names")
        }
        let rows = try tables(root["objects"], field: "objects")
        let objects = rows?.compactMap(readObject)
        let bulletinTable = root["bulletins"]?.table
        let bulletins = bulletinTable?["entries"]?.array?.compactMap { entry -> BulletinSetting? in
            guard let value = entry.string else { return nil }
            let fields = value.split(separator: "|", maxSplits: 4, omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 5, let seconds = Int(fields[2]), (60...86400).contains(seconds),
                  ["is", "rf", "both", "best"].contains(fields[3]) else { return nil }
            var item = BulletinSetting()
            item.slot = fields[0]
            item.group = fields[1]
            item.text = fields[4]
            item.intervalMinutes = seconds / 60
            item.toInternet = fields[3] != "rf"
            item.toRadio = fields[3] == "rf" || fields[3] == "both"
            item.enabled = bulletinTable?["enabled"]?.bool ?? false
            return item
        }
        return Imported(servers: servers, objects: objects, bulletins: bulletins,
                        objectNames: Dictionary(uniqueKeysWithValues: (objects ?? []).map { ($0.id, $0.name) }))
    }

    private static func readObject(_ row: TOMLTable) -> ObjectSetting? {
        let kind = row["kind"]?.string ?? "object"
        let shape = row["shape"]?.string ?? "point"
        let source = row["source"]?.string ?? "fixed"
        guard ["object", "item"].contains(kind), ["point", "line", "polygon"].contains(shape),
              ["fixed", "follow"].contains(source), row["query_only"]?.bool != true,
              let name = row["name"]?.string, !name.isEmpty, name.utf8.count <= 9,
              let lat = number(row["latitude"]), let lon = number(row["longitude"]),
              (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        var object = ObjectSetting()
        object.name = name
        object.item = kind == "item"
        object.latitude = lat
        object.longitude = lon
        object.following = source == "follow"
        object.symbol = (row["symbol_table"]?.string ?? "/") + (row["symbol"]?.string ?? "o")
        object.comment = row["comment"]?.string ?? ""
        object.group = row["qru_group"]?.string ?? ""
        object.intervalMinutes = max(1, min(1440, (row["interval_seconds"]?.int ?? 600) / 60))
        object.alive = row["alive"]?.bool ?? true
        object.enabled = row["enabled"]?.bool ?? true
        object.toInternet = row["internet"]?.bool ?? true
        object.toRadio = row["radio"]?.bool ?? false
        object.shapeStyle = row["line_style"]?.string ?? "j"
        if shape != "point" {
            guard let vertices = row["vertices"]?.array, vertices.count <= 64 else { return nil }
            let points = vertices.compactMap { entry -> ObjectSetting.ShapePoint? in
                guard let text = entry.string else { return nil }
                let fields = text.split { $0 == "," || $0.isWhitespace }
                guard fields.count == 2, let lat = Double(fields[0]), let lon = Double(fields[1]),
                      (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
                return .init(latitude: lat, longitude: lon)
            }
            guard points.count == vertices.count, points.count >= (shape == "polygon" ? 3 : 2) else { return nil }
            object.shape = points
            object.shapeClosed = shape == "polygon"
        }
        return object
    }

    static func write(_ text: String, defaults: UserDefaults = .standard) throws -> String {
        let root = try TOMLTable(string: text)
        if defaults.data(forKey: PortableServerPreset.key) != nil {
            let list: [PortableServerPreset] = SavedList.load(PortableServerPreset.key, defaults)
            let aprs = root["aprs"]?.table ?? TOMLTable()
            let previous = try tables(aprs["servers"], field: "aprs.servers") ?? []
            let rows = list.filter(\.valid).map { server in
                let row = previous.first(where: { $0["name"]?.string == server.name }) ?? TOMLTable()
                row["name"] = server.name
                row["host"] = server.host
                row["port"] = server.port
                return row as TOMLValueConvertible
            }
            aprs["servers"] = TOMLArray(rows)
            if root["aprs"] == nil { root["aprs"] = aprs }
        }

        if defaults.data(forKey: "ownObjects") != nil {
            let objects: [ObjectSetting] = SavedList.load("ownObjects", defaults)
            let previous = try tables(root["objects"], field: "objects") ?? []
            let anchors = defaults.dictionary(forKey: originalObjectNames) as? [String: String] ?? [:]
            let names = Set(anchors.values).union(objects.map(\.name))
            var rows: [TOMLValueConvertible] = previous.filter {
                guard let name = $0["name"]?.string else { return true }
                return !names.contains(name) || readObject($0) == nil
            }.map { $0 as TOMLValueConvertible }
            for object in objects {
                guard !rows.contains(where: { $0["name"]?.string == object.name }) else { continue }
                let name = anchors[object.id] ?? object.name
                let row = previous.first(where: { $0["name"]?.string == name && readObject($0) != nil }) ?? TOMLTable()
                writeObject(object, into: row)
                rows.append(row)
            }
            root["objects"] = TOMLArray(rows)
        }
        if defaults.data(forKey: "scheduledBulletins") != nil {
            let bulletins: [BulletinSetting] = SavedList.load("scheduledBulletins", defaults)
            let table = root["bulletins"]?.table ?? TOMLTable()
            let enabled = bulletins.contains(where: \.enabled)
            let entries = bulletins.filter { !enabled || $0.enabled }.prefix(20).compactMap { item -> String? in
                guard item.toInternet || item.toRadio else { return nil }
                let route = item.toRadio ? (item.toInternet ? "both" : "rf") : "is"
                let interval = min(1440, max(1, item.intervalMinutes)) * 60
                return "\(item.slot)|\(item.group)|\(interval)|\(route)|\(item.text)"
            }
            table["enabled"] = enabled
            table["entries"] = TOMLArray(entries.map { $0 as TOMLValueConvertible })
            if root["bulletins"] == nil { root["bulletins"] = table }
        }
        return root.convert() + "\n"
    }

    private static func writeObject(_ object: ObjectSetting, into row: TOMLTable) {
        row["name"] = object.name
        row["kind"] = object.item ? "item" : "object"
        row["source"] = object.following ? "follow" : "fixed"
        row["latitude"] = object.latitude
        row["longitude"] = object.longitude
        row["symbol_table"] = String(object.symbol.prefix(1))
        row["symbol"] = String(object.symbol.dropFirst().prefix(1))
        row["comment"] = object.fullComment
        row["qru_group"] = object.group.uppercased()
        let seconds = row["interval_seconds"]?.int
        if seconds.map({ $0 / 60 }) != object.intervalMinutes {
            row["interval_seconds"] = min(1440, max(1, object.intervalMinutes)) * 60
        }
        row["alive"] = object.alive
        row["enabled"] = object.enabled
        row["internet"] = object.toInternet
        row["radio"] = object.toRadio
        if object.shape.isEmpty {
            row["shape"] = "point"
            row["vertices"] = TOMLArray()
        } else {
            row["shape"] = object.shapeClosed ? "polygon" : "line"
            row["line_style"] = object.shapeStyle
            row["vertices"] = TOMLArray(object.shape.map { "\($0.latitude),\($0.longitude)" as TOMLValueConvertible })
        }
    }

    private static func tables(_ value: TOMLValueConvertible?, field: String) throws -> [TOMLTable]? {
        guard let value else { return nil }
        guard let array = value.array else { throw PortableSettings.Problem.field(field) }
        let result = array.compactMap(\.table)
        guard result.count == array.count else { throw PortableSettings.Problem.field(field) }
        return result
    }

    private static func number(_ value: TOMLValueConvertible?) -> Double? {
        value?.double ?? value?.int.map(Double.init)
    }
}
