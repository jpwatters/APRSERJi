#if os(tvOS)
import AprsCore
import Combine
import CoreLocation
import MapKit
import SwiftUI

/**
 APRSERJi on Apple TV: a big-screen map of the stations around home, the station list, messages, bulletins and the
 connection settings, all driven by the Siri Remote. It runs the same shared APRS core and connection model as the
 iPhone, iPad and Mac apps (AprsModel), with a TV layout instead of their windows and panels.

 Apple TV has no GPS, so "home" is the beacon's fixed position from settings, else the map's last center, else the
 Apple TV's approximate location.
 */
@main
struct APRSERJiTVApp: App {
    var body: some Scene {
        WindowGroup { TVRootView() }
    }
}

struct TVRootView: View {
    @ObservedObject private var model = AprsModel.shared
    @StateObject private var home = TVHome()
    @AppStorage("callsign") private var callsign = ""
    @AppStorage("server") private var server = "rotate.aprs2.net"
    @AppStorage("port") private var port = "14580"
    @AppStorage("enableSending") private var enableSending = false
    @AppStorage("tvRangeMiles") private var rangeMiles = 100
    @AppStorage("autoConnectEnabled") private var autoConnect = true
    @State private var selected: String?
    @State private var tab = 0
    @State private var triedAutoConnect = false
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        TabView(selection: $tab) {
            TVMapView(stations: model.stations, home: home.coordinate, rangeMiles: rangeMiles, selected: $selected)
                .tabItem { Label("Map", systemImage: "map") }.tag(0)
            TVStationsView(stations: model.stations, home: home.coordinate, selected: $selected, onShow: { tab = 0 })
                .tabItem { Label("Stations", systemImage: "list.bullet") }.tag(1)
            TVMessagesView(model: model, account: normalizedCallsign(callsign))
                .tabItem { Label("Messages", systemImage: "bubble.left.and.bubble.right") }.tag(2)
            TVBulletinsView(bulletins: model.bulletins)
                .tabItem { Label("Bulletins", systemImage: "megaphone") }.tag(3)
            TVSettingsView(model: model, home: home, connect: connect)
                .tabItem { Label("Settings", systemImage: "gearshape") }.tag(4)
        }
        .onReceive(tick) { _ in
            _ = model.refresh()
            if !triedAutoConnect, home.ready {
                triedAutoConnect = true
                if autoConnect && canConnectQuietly { connect() }
            }
        }
        .onAppear { home.locate() }
    }

    /** A valid callsign, and a saved passcode unless the station is receive-only. */
    private var canConnectQuietly: Bool {
        let account = normalizedCallsign(callsign)
        return AprsProtocol.shared.validCallsign(value: account)
            && (!enableSending || PortableSettingsDisk.load(for: account) != nil)
    }

    @discardableResult
    func connect() -> Bool {
        let account = normalizedCallsign(callsign)
        guard AprsProtocol.shared.validCallsign(value: account),
              let tcpPort = Int32(port.trimmingCharacters(in: .whitespaces)) else { return false }
        let passcode = enableSending ? (PortableSettingsDisk.load(for: account) ?? "-1") : "-1"
        let area = CoverageArea(name: "Home", coordinate: home.coordinate, radiusMiles: RangeSetting.clamp(rangeMiles))
        return model.connect(account: account, passcode: passcode,
                             host: server.trimmingCharacters(in: .whitespaces), port: tcpPort,
                             areas: [area], watch: [])
    }
}

// MARK: Home position

/** Where the map centers and the receive area is drawn: fixed beacon position, last map center or the TV's location. */
@MainActor
final class TVHome: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var coordinate = CLLocationCoordinate2D(latitude: 42.36, longitude: -71.06)
    @Published private(set) var source = "Default"
    @Published private(set) var ready = false
    private let manager = CLLocationManager()

    func locate() {
        let d = UserDefaults.standard
        if let fixed = BeaconSync.fixedCoordinate(d) {
            set(fixed, "Fixed position from settings")
        } else if d.object(forKey: "mapLatitude") != nil {
            set(CLLocationCoordinate2D(latitude: d.double(forKey: "mapLatitude"), longitude: d.double(forKey: "mapLongitude")),
                "Last map center")
        }
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways: if source != "Fixed position from settings" { manager.requestLocation() }
        default: break
        }
        // Don't hold up auto-connect waiting for a location that may never come.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { self.ready = true }
    }

    func useMapCenter(_ center: CLLocationCoordinate2D) {
        UserDefaults.standard.set(center.latitude, forKey: "mapLatitude")
        UserDefaults.standard.set(center.longitude, forKey: "mapLongitude")
        set(center, "Map center")
    }

    private func set(_ c: CLLocationCoordinate2D, _ how: String) {
        coordinate = c
        source = how
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            let status = manager.authorizationStatus
            if (status == .authorizedWhenInUse || status == .authorizedAlways), self.source != "Fixed position from settings" {
                manager.requestLocation()
            } else if status != .notDetermined {
                self.ready = true
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let fix = locations.last else { return }
        Task { @MainActor in
            if self.source != "Fixed position from settings" { self.set(fix.coordinate, "This Apple TV's location") }
            self.ready = true
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.ready = true }
    }
}

// MARK: Map

struct TVMapView: View {
    let stations: [StationDetail]
    let home: CLLocationCoordinate2D
    let rangeMiles: Int
    @Binding var selected: String?
    @State private var span = 1.5

    var body: some View {
        ZStack(alignment: .topTrailing) {
            TVMap(stations: stations, home: home, span: span, selected: selected)
                .ignoresSafeArea()
            VStack(alignment: .trailing, spacing: 16) {
                HStack(spacing: 16) {
                    Button { span = max(0.05, span / 2) } label: { Image(systemName: "plus.magnifyingglass") }
                    Button { span = min(40, span * 2) } label: { Image(systemName: "minus.magnifyingglass") }
                    Button { selected = nil; span = 1.5 } label: { Image(systemName: "house") }
                }
                Text("\(stations.count) stations").font(.caption).padding(8)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                if let call = selected, let s = stations.first(where: { $0.callsign == call }) {
                    TVStationCard(station: s, home: home).frame(width: 520)
                }
            }
            .padding(48)
        }
    }
}

/** MKMapView with a marker per station, using the shared APRS symbol artwork. */
struct TVMap: UIViewRepresentable {
    let stations: [StationDetail]
    let home: CLLocationCoordinate2D
    let span: Double
    let selected: String?

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.register(MKMarkerAnnotationView.self, forAnnotationViewWithReuseIdentifier: "station")
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let center = selected.flatMap { call in stations.first { $0.callsign == call } }
            .map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) } ?? home
        let key = "\(center.latitude),\(center.longitude),\(span)"
        if context.coordinator.lastRegion != key {
            context.coordinator.lastRegion = key
            map.setRegion(MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span)),
                          animated: true)
        }
        // Update markers in place: remove the gone, move the moved, add the new.
        var existing: [String: TVStationAnnotation] = [:]
        for case let a as TVStationAnnotation in map.annotations { existing[a.callsign] = a }
        var keep = Set<String>()
        for s in stations.prefix(1500) {
            keep.insert(s.callsign)
            let c = CLLocationCoordinate2D(latitude: s.latitude, longitude: s.longitude)
            if let a = existing[s.callsign] {
                if a.coordinate.latitude != c.latitude || a.coordinate.longitude != c.longitude { a.coordinate = c }
            } else {
                map.addAnnotation(TVStationAnnotation(station: s))
            }
        }
        map.removeAnnotations(existing.values.filter { !keep.contains($0.callsign) })
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var lastRegion = ""

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let station = annotation as? TVStationAnnotation else { return nil }
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: "station", for: annotation) as! MKMarkerAnnotationView
            view.markerTintColor = station.tint
            view.glyphImage = station.symbol
            view.titleVisibility = .visible
            view.displayPriority = .defaultHigh
            view.clusteringIdentifier = "stations"
            return view
        }
    }
}

final class TVStationAnnotation: NSObject, MKAnnotation {
    let callsign: String
    @objc dynamic var coordinate: CLLocationCoordinate2D
    let tint: UIColor
    let symbol: UIImage?
    var title: String? { callsign }

    init(station s: StationDetail) {
        callsign = s.callsign
        coordinate = CLLocationCoordinate2D(latitude: s.latitude, longitude: s.longitude)
        switch s.kind {
        case "weather": tint = .systemTeal
        case "object": tint = .systemOrange
        case "item": tint = .systemPurple
        default: tint = .systemRed
        }
        symbol = SharedAprsArtwork.identifier(table: s.symbolTable, symbol: s.symbol).flatMap { SharedAprsArtwork.image(named: $0) }
    }
}

// MARK: Stations

struct TVStationsView: View {
    let stations: [StationDetail]
    let home: CLLocationCoordinate2D
    @Binding var selected: String?
    let onShow: () -> Void
    @State private var search = ""

    var body: some View {
        NavigationStack {
            let pattern = SearchPattern(search)
            let sorted = stations
                .filter { pattern.matches($0.callsign) || pattern.matches($0.comment) }
                .sorted { distance($0) < distance($1) }
            List(sorted.prefix(300), id: \.callsign) { s in
                NavigationLink {
                    VStack(alignment: .leading, spacing: 24) {
                        TVStationCard(station: s, home: home)
                        Button("Show on map") { selected = s.callsign; onShow() }
                    }
                    .padding(60)
                } label: {
                    HStack {
                        Text(s.callsign).font(.headline.monospaced())
                        Text(s.comment).lineLimit(1).foregroundStyle(.secondary)
                        Spacer()
                        Text(Units.distance(distance(s), metric: UserDefaults.standard.bool(forKey: "useMetric")))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .searchable(text: $search, prompt: "Callsign or comment (* ? wildcards)")
            .navigationTitle("Stations")
            .overlay { if stations.isEmpty { ContentUnavailableView("No stations yet", systemImage: "antenna.radiowaves.left.and.right", description: Text("Connect on the Settings tab.")) } }
        }
    }

    private func distance(_ s: StationDetail) -> Double {
        Geo.distance(home, CLLocationCoordinate2D(latitude: s.latitude, longitude: s.longitude))
    }
}

struct TVStationCard: View {
    let station: StationDetail
    let home: CLLocationCoordinate2D

    var body: some View {
        let at = CLLocationCoordinate2D(latitude: station.latitude, longitude: station.longitude)
        let metric = UserDefaults.standard.bool(forKey: "useMetric")
        VStack(alignment: .leading, spacing: 10) {
            Text(station.callsign).font(.title2.bold().monospaced())
            if !station.comment.isEmpty { Text(station.comment) }
            Text("\(Units.distance(Geo.distance(home, at), metric: metric)) \(Units.compass(Geo.bearing(from: home, to: at))) · heard \(station.heardAt.formatted(.relative(presentation: .named)))")
                .foregroundStyle(.secondary)
            if station.hasWeather, let t = station.temperatureC?.doubleValue {
                Text(metric ? String(format: "%.0f °C", t) : String(format: "%.0f °F", t * 9 / 5 + 32))
            }
            if let platform = station.platform { Text(platform).font(.caption).foregroundStyle(.secondary) }
            Text(station.heardOnRadio ? "Heard on RF\(station.port.isEmpty ? "" : " (\(station.port))")" : "Via APRS-IS")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(24)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: Messages

struct TVMessagesView: View {
    @ObservedObject var model: AprsModel
    let account: String
    @State private var peers: [String] = []
    @State private var newPeer = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("New message to callsign", text: $newPeer)
                        NavigationLink("Write") { TVConversationView(model: model, account: account, peer: normalizedCallsign(newPeer)) }
                            .disabled(!AprsProtocol.shared.validCallsign(value: normalizedCallsign(newPeer)))
                    }
                }
                Section("Conversations") {
                    ForEach(peers, id: \.self) { peer in
                        NavigationLink(peer) { TVConversationView(model: model, account: account, peer: peer) }
                    }
                }
            }
            .navigationTitle("Messages")
            .task(id: model.revision) {
                guard let core = model.core, !account.isEmpty else { return }
                peers = (try? await core.conversations(account: account)) ?? []
            }
        }
    }
}

struct TVConversationView: View {
    @ObservedObject var model: AprsModel
    let account: String
    let peer: String
    @State private var rows: [ChatRow] = []
    @State private var draft = ""
    @State private var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            List(rows, id: \.id) { row in
                HStack {
                    if row.outgoing { Spacer() }
                    VStack(alignment: row.outgoing ? .trailing : .leading) {
                        Text(row.body)
                        Text(Date(timeIntervalSince1970: Double(row.time) / 1000).formatted(date: .omitted, time: .shortened)
                             + (row.outgoing ? " · " + WatchSnapshot.deliveryText(row.status) : ""))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if !row.outgoing { Spacer() }
                }
            }
            HStack {
                TextField("Message to \(peer)", text: $draft)
                Button("Send") { send() }.disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(40)
        .navigationTitle(peer)
        .task(id: model.revision) { await load() }
    }

    private func load() async {
        guard let core = model.core else { return }
        rows = (try? await core.messages(account: account, peer: peer)) ?? []
        try? await core.markRead(account: account, peer: peer)
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let core = model.core, AprsMessages.shared.validLongText(text: text) else {
            note = "Up to 300 printable characters, without { | or ~."
            return
        }
        Task {
            try? await core.enqueue(account: account, peer: peer, body: text)
            draft = ""
            note = model.running ? nil : "Queued; it goes out when APRSERJi connects."
            await load()
        }
    }
}

// MARK: Bulletins

struct TVBulletinsView: View {
    let bulletins: [AprsBulletin]

    var body: some View {
        NavigationStack {
            List(Array(bulletins.reversed().enumerated()), id: \.offset) { _, b in
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(b.sender) · \(b.destination)").font(.headline.monospaced())
                    Text(b.text)
                    Text(Date(timeIntervalSince1970: Double(b.time) / 1000).formatted(date: .abbreviated, time: .shortened))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Bulletins")
            .overlay { if bulletins.isEmpty { ContentUnavailableView("No bulletins heard", systemImage: "megaphone") } }
        }
    }
}

// MARK: Settings

struct TVSettingsView: View {
    @ObservedObject var model: AprsModel
    @ObservedObject var home: TVHome
    let connect: () -> Bool
    @AppStorage("callsign") private var callsign = ""
    @AppStorage("server") private var server = "rotate.aprs2.net"
    @AppStorage("port") private var port = "14580"
    @AppStorage("enableSending") private var enableSending = false
    @AppStorage("tvRangeMiles") private var rangeMiles = 100
    @AppStorage("autoConnectEnabled") private var autoConnect = true
    @AppStorage("useMetric") private var metric = false
    @State private var passcode = ""
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Connection") {
                    HStack {
                        Button(model.running ? "Disconnect" : "Connect") {
                            if model.running { model.disconnect() } else { save(); message = connect() ? nil : "Check the callsign and port." }
                        }
                        Text(model.status).foregroundStyle(.secondary)
                    }
                    if let message { Text(message).foregroundStyle(.orange) }
                    TextField("Callsign", text: $callsign)
                    TextField("Server", text: $server)
                    TextField("Port", text: $port)
                    Toggle("Enable sending (messages need a passcode)", isOn: $enableSending)
                    SecureField(PortableSettingsDisk.load(for: normalizedCallsign(callsign)) != nil
                                ? "Passcode (saved; type to replace)" : "APRS-IS passcode", text: $passcode)
                    Toggle("Connect automatically at launch", isOn: $autoConnect)
                }
                Section("Area") {
                    Picker("Range", selection: $rangeMiles) {
                        ForEach([25, 50, 100, 200, 300, 500], id: \.self) { Text(Units.rangeLabel($0, metric: metric)).tag($0) }
                    }
                    LabeledContent("Center", value: home.source)
                    LabeledContent("Position", value: String(format: "%.4f, %.4f", home.coordinate.latitude, home.coordinate.longitude))
                    Toggle("Metric units", isOn: $metric)
                }
                Section {
                    Text(AppInfo.versionLine).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
        }
    }

    private func save() {
        callsign = normalizedCallsign(callsign)
        let typed = passcode.trimmingCharacters(in: .whitespaces)
        if !typed.isEmpty, PortableSettings.validPasscode(typed) {
            try? PortableSettingsDisk.save(passcode: typed)
            passcode = ""
        }
    }
}

private extension Units {
    static func rangeLabel(_ miles: Int, metric: Bool) -> String {
        metric ? "\(Int((Double(miles) * 1.609344).rounded())) km" : "\(miles) mi"
    }
}
#endif
