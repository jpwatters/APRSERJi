import AprsCore
import Foundation
import CryptoKit
import MapKit
import SwiftUI

#if !os(tvOS)  // Not part of the Apple TV app (TVApp.swift has its own screens).
/**
 * Map tiles kept on disk, per tile server, so the map works offline. Tiles the map loads are always cached;
 * the preloader can also fetch an area ahead of time — only from servers whose policy allows it.
 */
enum TileCache {
    /** Cached tiles younger than this are used without asking the server again. */
    static let freshSeconds: TimeInterval = 7 * 24 * 3600

    static var root: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("APRSERJi-Tiles", isDirectory: true)
    }

    static func file(_ preset: TilePreset, z: Int, x: Int, y: Int, template: String? = nil) -> URL {
        root.appendingPathComponent(preset.cacheFolder(template: template), isDirectory: true)
            .appendingPathComponent("\(z)/\(x)/\(y).png")
    }

    static func read(_ preset: TilePreset, z: Int, x: Int, y: Int, template: String? = nil) -> (data: Data, age: TimeInterval)? {
        let url = file(preset, z: z, x: x, y: y, template: template)
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        return (data, Date().timeIntervalSince(modified))
    }

    static func write(_ preset: TilePreset, z: Int, x: Int, y: Int, data: Data, template: String? = nil) {
        let url = file(preset, z: z, x: x, y: y, template: template)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    static func download(_ preset: TilePreset, z: Int, x: Int, y: Int, url: URL, template: String? = nil, completion: @escaping (Data?) -> Void) {
        var request = URLRequest(url: url, timeoutInterval: 15)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1"
        request.setValue("APRSERJi/\(version) (+https://github.com/kj4dxk/APRSERJi)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, response, _ in
            if let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode),
               let data, !data.isEmpty {
                write(preset, z: z, x: x, y: y, data: data, template: template)
                completion(data)
            } else {
                completion(nil)
            }
        }.resume()
    }

    /** Total size and tile count on disk. */
    static func usage() -> (bytes: Int64, tiles: Int) {
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey]) else { return (0, 0) }
        var bytes: Int64 = 0
        var tiles = 0
        for case let url as URL in walker where url.pathExtension == "png" {
            bytes += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
            tiles += 1
        }
        return (bytes, tiles)
    }

    static func clear() { try? FileManager.default.removeItem(at: root) }

    /** Deletes the least recently used tiles until the cache fits [maxBytes]. Returns how many were removed. */
    @discardableResult
    static func prune(maxBytes: Int64) -> Int {
        guard maxBytes > 0, let walker = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { return 0 }
        var files: [(url: URL, size: Int64, date: Date)] = []
        var total: Int64 = 0
        for case let url as URL in walker where url.pathExtension == "png" {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let size = Int64(values?.fileSize ?? 0)
            files.append((url, size, values?.contentModificationDate ?? .distantPast))
            total += size
        }
        guard total > maxBytes else { return 0 }
        var removed = 0
        for file in files.sorted(by: { $0.date < $1.date }) where total > maxBytes {
            try? FileManager.default.removeItem(at: file.url)
            total -= file.size
            removed += 1
        }
        return removed
    }

    /** The cache size limit from Setup, in bytes (0 for no limit). */
    static var budgetBytes: Int64 {
        Int64(UserDefaults.standard.object(forKey: "tileBudgetMB") as? Int ?? 1024) * 1_048_576
    }


}

extension TilePreset {
    func cacheFolder(template: String?) -> String {
        switch self {
        case .project: return "pdeffenb"
        case .community: return "openstreetmap"
        case .custom:
            let hash = SHA256.hash(data: Data((template ?? self.template).utf8))
            return "custom-" + hash.map { String(format: "%02x", $0) }.joined()
        }
    }
    /**
     * The OpenStreetMap Foundation's tile policy forbids bulk downloading from tile.openstreetmap.org, so
     * preloading is offered only for the project's own server. Tiles you view are cached either way.
     */
    var allowsPreload: Bool { self == .project }
}

/** Downloads every tile of the visible area for a range of zoom levels, two at a time. */
@MainActor
final class TilePreloader: ObservableObject {
    static let shared = TilePreloader()
    static var maximumTiles: Int {
        min(5000, max(1, UserDefaults.standard.object(forKey: "offlineTileLimit") as? Int ?? 5000))
    }

    @Published private(set) var busy = false
    @Published private(set) var done = 0
    @Published private(set) var total = 0
    @Published private(set) var failed = 0
    @Published var usage = TileCache.usage()
    private var job: Task<Void, Never>?

    func plan(region: MKCoordinateRegion, from: Int, to: Int) -> [TileBand] {
        let coordinates = [region.center.latitude, region.center.longitude,
                           region.span.latitudeDelta, region.span.longitudeDelta]
        guard coordinates.allSatisfy({ $0.isFinite }), (0...18).contains(from), (from...18).contains(to) else { return [] }

        let latitudeSpan = min(180, max(0, region.span.latitudeDelta)) / 2
        let longitudeSpan = min(360, max(0, region.span.longitudeDelta)) / 2
        func latitude(_ value: Double) -> Double { min(85.05113, max(-85.05113, value)) }
        func longitude(_ value: Double) -> Double {
            let wrapped = value.truncatingRemainder(dividingBy: 360)
            if wrapped > 180 { return wrapped - 360 }
            if wrapped < -180 { return wrapped + 360 }
            return wrapped
        }
        return TilePlan.shared.bands(
            south: latitude(region.center.latitude - latitudeSpan),
            west: longitudeSpan == 180 ? -180 : longitude(region.center.longitude - longitudeSpan),
            north: latitude(region.center.latitude + latitudeSpan),
            east: longitudeSpan == 180 ? 180 : longitude(region.center.longitude + longitudeSpan),
            minZoom: Int32(from), maxZoom: Int32(to))
    }

    func start(_ preset: TilePreset, bands: [TileBand], center: CLLocationCoordinate2D) {
        let count = bands.reduce(Int64(0)) { $0 + $1.count }
        guard !busy, preset.allowsPreload, count > 0, count <= Int64(Self.maximumTiles) else { return }
        let work = AppleTileCoverage.shared.centerOut(bands: bands, latitude: center.latitude, longitude: center.longitude)
            .map { (z: Int($0.z), x: Int($0.x), y: Int($0.y)) }
        busy = true
        done = 0
        failed = 0
        total = work.count
        job = Task {
            await withTaskGroup(of: Bool.self) { group in
                var next = 0
                while next < min(2, work.count) {
                    let tile = work[next]
                    next += 1
                    group.addTask { await TilePreloader.fetch(preset, tile) }
                }
                while let ok = await group.next() {
                    if Task.isCancelled { group.cancelAll(); break }
                    done += 1
                    if !ok { failed += 1 }
                    if next < work.count {
                        let tile = work[next]
                        next += 1
                        group.addTask { await TilePreloader.fetch(preset, tile) }
                    }
                }
            }
            usage = TileCache.usage()
            busy = false
        }
    }

    /** One tile: skipped when a fresh copy is cached, otherwise downloaded into the cache. */
    nonisolated static func fetch(_ preset: TilePreset, _ tile: (z: Int, x: Int, y: Int)) async -> Bool {
        if let cached = TileCache.read(preset, z: tile.z, x: tile.x, y: tile.y), cached.age < TileCache.freshSeconds {
            return true
        }
        guard let url = URL(string: preset.template.replacingOccurrences(of: "{z}", with: "\(tile.z)")
            .replacingOccurrences(of: "{x}", with: "\(tile.x)")
            .replacingOccurrences(of: "{y}", with: "\(tile.y)")) else { return false }
        return await withCheckedContinuation { continuation in
            TileCache.download(preset, z: tile.z, x: tile.x, y: tile.y, url: url) { data in
                continuation.resume(returning: data != nil)
            }
        }
    }

    func cancel() { job?.cancel() }

    func clear() {
        TileCache.clear()
        usage = TileCache.usage()
    }
}

/** Setup ▸ Offline maps. */
struct OfflineMapsSection: View {
    @ObservedObject private var loader = TilePreloader.shared
    @AppStorage("tilePreset") private var tilePreset: TilePreset = .project
    @State private var extraLevels = 3
    @State private var radiusMiles = 0
    @AppStorage("tileBudgetMB") private var budget = 1024

    var body: some View {
        Section {
            LabeledContent("On this device",
                           value: "\(loader.usage.tiles.formatted()) tiles · \(ByteCountFormatter.string(fromByteCount: loader.usage.bytes, countStyle: .file))")
            if loader.busy {
                ProgressView(value: Double(loader.done), total: Double(max(1, loader.total))) {
                    Text("Downloading \(loader.done) of \(loader.total) tiles" + (loader.failed > 0 ? " · \(loader.failed) failed" : ""))
                }
                Button("Stop", role: .cancel) { loader.cancel() }
            } else if tilePreset.allowsPreload {
                Picker("Coverage", selection: $radiusMiles) {
                    Text("Visible map").tag(0)
                    ForEach([5, 10, 25, 50, 100], id: \.self) { miles in
                        Text("\(miles) mi from map center").tag(miles)
                    }
                }
                let firstZoom = min(18, MapViewport.zoom)
                let lastZoom = min(18, firstZoom + extraLevels)
                Stepper("Zoom levels \(firstZoom)–\(lastZoom)",
                        value: $extraLevels, in: 0...6)
                let bands: [TileBand] = MapViewport.region.map {
                    if radiusMiles == 0 { return loader.plan(region: $0, from: firstZoom, to: lastZoom) }
                    return AppleTileCoverage.shared.radius(latitude: $0.center.latitude, longitude: $0.center.longitude,
                                                           miles: Double(radiusMiles), low: Int32(firstZoom), high: Int32(lastZoom))
                } ?? []
                let count = bands.reduce(Int64(0)) { $0 + $1.count }
                Button("Download map area (\(count.formatted()) tiles)") {
                    if let region = MapViewport.region { loader.start(tilePreset, bands: bands, center: region.center) }
                }
                .disabled(count == 0 || count > Int64(TilePreloader.maximumTiles))
                if count > Int64(TilePreloader.maximumTiles) {
                    Text("That is more than \(TilePreloader.maximumTiles.formatted()) tiles. Zoom the map in or choose fewer levels.")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            Picker("Keep at most", selection: $budget) {
                ForEach([250, 500, 1024, 2048, 5120, 0], id: \.self) { mb in
                    Text(mb == 0 ? "No limit" : mb >= 1024 ? "\(mb / 1024) GB" : "\(mb) MB").tag(mb)
                }
            }
            .onChange(of: budget) { _, _ in
                DispatchQueue.global(qos: .utility).async {
                    TileCache.prune(maxBytes: TileCache.budgetBytes)
                    let usage = TileCache.usage()
                    DispatchQueue.main.async { loader.usage = usage }
                }
            }
            Button("Clear map cache", role: .destructive) { loader.clear() }
                .disabled(loader.busy)
        } header: {
            Text("Offline maps")
        } footer: {
            Text(tilePreset.allowsPreload
                 ? "Every tile the map shows is kept for offline use. Download visible map area fetches the area on the map now, from its current zoom level in, from the \(tilePreset.rawValue) server."
                 : "Every tile the map shows is kept for offline use. The OpenStreetMap tile policy forbids bulk downloads, so switch the map's tiles to pdeffenb to download an area ahead of time.")
        }
        .onAppear { loader.usage = TileCache.usage() }
    }
}

struct OfflineMapsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form { OfflineMapsSection() }
                .formStyle(.grouped)
                .navigationTitle("Offline maps")
                .toolbar { Button("Done") { dismiss() } }
        }
        #if os(macOS)
        .frame(minWidth: 400, minHeight: 300)
        #endif
    }
}
#endif
