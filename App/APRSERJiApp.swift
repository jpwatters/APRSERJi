import AprsCore
import MapKit
import SwiftUI
import UniformTypeIdentifiers

#if !os(tvOS)
@main
@MainActor
struct APRSERJiApp: App {
    @ObservedObject private var model = AprsModel.shared

    init() {
        try? PortableSettingsDisk.loadExternalFile()
        // Become the notification delegate before any notification tap is delivered.
        _ = MessageNotifier.shared
        #if os(iOS)
        // Listen to the Watch from launch: a Beacon now from the Watch can launch the app in the background.
        _ = WatchCompanion.shared
        #endif
        #if os(macOS)
        AppQuitSaver.shared.install()
        #endif
    }

    var body: some Scene {
        WindowGroup(AppInfo.title) {
            StationMap(model: model)
                #if os(macOS)
                .background(WindowAccessor())
                #endif
        }
        #if os(macOS)
        .commands {
            CommandGroup(after: .help) {
                Link("APRSERJi Releases", destination: AppInfo.releasesURL)
            }
            CommandGroup(after: .windowSize) {
                Button("Reset Window Size") { MainWindow.resetSize() }
                    .keyboardShortcut("0", modifiers: [.command, .option])
            }
        }
        #endif
    }
}

#endif

/** The app's name and version, as shown in the title bar: "APRSERJi 0.5.5". */
enum AppInfo {
    static let releasesURL = URL(string: "https://github.com/jpwatters/APRSERJi/releases")!
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    static let title = version.isEmpty ? "APRSERJi" : "APRSERJi \(version)"
    static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    /** "APRSERJi 0.5.5 (build 9)", at the bottom of Setup. */
    static let versionLine = title + (build.isEmpty ? "" : " (build \(build))")
}

@MainActor
final class AprsModel: ObservableObject {
    /** The one connection, shared by the window and the Watch companion's background beacon. */
    static let shared = AprsModel()

    @Published private(set) var core: AppleAprs?
    @Published private(set) var running = false
    @Published private(set) var stations: [StationDetail] = []
    @Published private(set) var status = "Disconnected"
    @Published private(set) var revision: Int64 = 0
    @Published private(set) var chatError: String?
    @Published private(set) var loginReply: String?
    @Published private(set) var tracks: [String: [TrackPoint]] = [:]
    @Published private(set) var telemetry: [String: TelemetryReport] = [:]
    @Published private(set) var bulletins: [AprsBulletin] = []

    private init() { retryStartup() }

    func retryStartup() {
        guard core == nil else { return }
        do {
            // The screenshot tour keeps its demo chats apart from yours, and starts fresh each run.
            let support = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
            ).appendingPathComponent(Tour.enabled ? "APRSERJi-Tour" : "APRSERJi", isDirectory: true)
            if Tour.enabled { try? FileManager.default.removeItem(at: support) }
            try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1"
            core = try AppleAprs(
                path: support.appendingPathComponent("chats.sqlite").path, applicationVersion: version
            )
            if !Tour.enabled { Task.detached(priority: .utility) { await DeviceRegistryRefresh.run(in: support) } }
        } catch {
            core = nil
        }
    }

    private(set) var areas: [CoverageArea] = []
    /** Watched callsigns in the current connection's buddy filter. */
    private(set) var watch: [String] = []
    private var session: (account: String, passcode: String, host: String, port: Int32)?
    private var lastAreaChange = Date.distantPast

    func connect(account: String, passcode: String, host: String, port: Int32,
                 areas: [CoverageArea], watch: [String]) -> Bool {
        guard let core, !areas.isEmpty,
              core.startAreas(callsign: account, passcode: passcode, host: host, port: port,
                              areas: Self.encode(areas), extraFilter: WatchList.serverFilter(watch),
                              backupServers: PortableServerPreset.backups()) else { return false }
        session = (account, passcode, host, port)
        self.areas = areas
        self.watch = watch
        lastAreaChange = Date()
        status = "Connecting"
        running = true
        return true
    }

    /**
     * Reconnects with new areas when a wanted area is not well inside an area already covered (its center
     * more than half that area's radius away, or a larger radius wanted), at most once every two minutes.
     * [force] applies edited ranges at once. The server filter is fixed at login.
     */
    func updateCoverage(_ wanted: [CoverageArea], watch wantedWatch: [String], force: Bool = false) {
        guard running, let session, !wanted.isEmpty else { return }
        if !force {
            guard Date().timeIntervalSince(lastAreaChange) >= 120 else { return }
            let uncovered = wanted.contains { want in
                !areas.contains { have in
                    have.radiusMiles >= want.radiusMiles
                        && Geo.distance(want.coordinate, have.coordinate) <= Double(have.radiusMiles) * 1609.344 / 2
                }
            }
            guard uncovered else { return }
        }
        _ = connect(account: session.account, passcode: session.passcode, host: session.host,
                    port: session.port, areas: wanted, watch: wantedWatch)
    }

    private static func encode(_ areas: [CoverageArea]) -> String {
        areas.map { area in
            let km = min(2000, max(1, Int((Double(area.radiusMiles) * 1.609344).rounded())))
            return String(format: "%.4f,%.4f,%d", area.coordinate.latitude, area.coordinate.longitude, km)
        }.joined(separator: ";")
    }

    func disconnect() {
        core?.stop()
        session = nil
        areas = []
        watch = []
        running = false
        stations = []
        loginReply = nil
        status = "Disconnected"
        chatError = nil
    }

    /** Updates published state and returns chat messages that arrived since the last call. */
    @discardableResult
    func refresh() -> [IncomingAlert] {
        guard let core else { return [] }
        if revision != core.revision { revision = core.revision }
        if chatError != core.chatError { chatError = core.chatError }
        // Stations heard on the radio arrive even without an APRS-IS connection.
        let snapshot = core.stationDetails
        if stations != snapshot { stations = snapshot }
        let nextTracks = core.stationTracks
        if tracks != nextTracks { tracks = nextTracks }
        let nextTelemetry = core.telemetryReports
        if telemetry != nextTelemetry { telemetry = nextTelemetry }
        let nextBulletins = core.bulletins
        if bulletins != nextBulletins { bulletins = nextBulletins }
        guard running else { return [] }
        if loginReply != core.loginReply { loginReply = core.loginReply }
        let nextStatus: String
        switch core.connectionState {
        case "VERIFIED": nextStatus = "Verified"
        case "RECEIVING": nextStatus = "Receiving"
        case "RECONNECTING": nextStatus = "Reconnecting"
        default: nextStatus = "Connecting"
        }
        if status != nextStatus { status = nextStatus }
        return core.takeIncomingAlerts()
    }
}

// The iPhone, iPad and Mac window. Apple TV has its own interface (TVApp.swift).
#if !os(tvOS)
private struct StationMap: View {
    @ObservedObject var model: AprsModel
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("callsign") private var callsign = ""
    @AppStorage("server") private var server = "rotate.aprs2.net"
    @AppStorage("port") private var port = "14580"
    @AppStorage("tilePreset") private var tilePreset: TilePreset = .project
    @AppStorage("customTileURL") private var customTileURL = ""
    @AppStorage("mapOnlineEnabled") private var mapOnlineEnabled = true
    @AppStorage("offlineTilesOnly") private var offlineTilesOnly = false
    @AppStorage(PortableServerPreset.key) private var serverPresetData = Data()
    private var serverPresets: [PortableServerPreset] {
        (try? JSONDecoder().decode([PortableServerPreset].self, from: serverPresetData)) ?? []
    }
    @StateObject private var gps = GPSTracker()
    @State private var followGPS = true
    @AppStorage("enableSending") private var enableSending = false
    @State private var passcode = ""
    /** Passcode used for the current connection, saved to the Keychain once the server verifies it. */
    @State private var hasSavedPasscode = false
    @State private var validationError = false
    @State private var recipient = ""
    @State private var selectedStation: String?
    @State private var tab = 0
    @AppStorage("mapLatitude") private var savedLatitude = 42.36
    @AppStorage("mapLongitude") private var savedLongitude = -71.06
    @State private var center = StationMap.savedCenter()
    @State private var focus: MapFocus?
    @State private var stationPath: [String] = []
    @AppStorage("stationDisplayClearedAtMillis") private var stationDisplayClearedAtMillis = 0.0
    @AppStorage("restoreStationMinutes") private var restoreStationMinutes = 60
    @State private var restoredStations: [StationDetail] = []
    @State private var displayClock = Date()
    @State private var showMapControls = false
    /** Height of the map settings, so their scroll view is no taller than they are. */
    @State private var mapControlsHeight: CGFloat = 0
    @State private var calloutPoint: CGPoint?
    @State private var mapGroup: MapGroup?
    @State private var whoIsCallsign: String?
    @ObservedObject private var warnings = NWSWarnings.shared
    @AppStorage("layerTracks") private var layerTracks = true
    @AppStorage("layerCoverage") private var layerCoverage = false
    @AppStorage("layerDeadReckoning") private var layerDeadReckoning = true
    @AppStorage("layerRings") private var layerRings = false
    @AppStorage("ringSpacingMiles") private var ringSpacing = 10.0
    @AppStorage("ringCount") private var ringCount = 4
    @AppStorage("nwsEnabled") private var nwsEnabled = true
    /** Set at launch when a verified passcode is saved; the app connects on its own at this time. */
    @AppStorage("aprsISDeliberatelyDisconnected") private var deliberatelyDisconnected = false
    @State private var autoConnectAt: Date?
    /** GPS was left on with the GPS switch or the map bar's location button; it starts again at the next launch. */
    @AppStorage("gpsOn") private var gpsOn = false
    /** Auto connect at launch (Map Settings switch) and how many seconds to count down first. */
    @AppStorage("autoConnectEnabled") private var autoConnectEnabled = true
    #if os(iOS)
    /** Keep running off screen (iPhone and iPad): when switched away from, and when the screen is locked. */
    @AppStorage(BackgroundKeeper.backgroundKey) private var runInBackground = false
    @AppStorage(BackgroundKeeper.lockedKey) private var keepRunningWhenLocked = false
    #endif
    @AppStorage("autoConnectSeconds") private var autoConnectSeconds = 15
    @State private var releasePage: ReleasePage?
    @State private var importingLegacyStation = false
    @State private var legacyImportStatus: String?
    @State private var savingStationProfile = false
    @State private var stationProfile = StationProfileFile(data: Data())
    /** Seconds left when the countdown was paused; nil while it runs or when there is none. */
    @State private var autoConnectPaused: TimeInterval?
    @State private var autoConnectChecked = false
    @AppStorage("rangeGPSMiles") private var rangeGPS = 500
    @AppStorage("rangeLastFixMiles") private var rangeLastFix = 500
    @AppStorage("rangeCenterMiles") private var rangeCenter = 500
    @AppStorage("viewStations") private var viewStations = true
    @AppStorage("viewWeather") private var viewWeather = true
    @AppStorage("viewObjects") private var viewObjects = true
    @AppStorage("viewMovingOnly") private var viewMovingOnly = false
    @AppStorage("viewHideInfrastructure") private var viewHideInfrastructure = false
    @AppStorage("viewSource") private var viewSource: ViewSource = .all
    @AppStorage("viewMaxAgeMinutes") private var viewMaxAgeMinutes = 0
    @AppStorage("viewMaxMiles") private var viewMaxMiles = 0
    @AppStorage("viewWatchList") private var viewWatchList = ""
    /** The station a CAT program asked to track (MT=CALL); the map follows it. */
    @State private var trackedCall: String?
    @State private var trackedCoordinate: CLLocationCoordinate2D?
    /** One-shot zoom steps from a CAT program (MP=01 / MP=-01). */
    @State private var mapZoom: MapZoom?
    /** A short note about a CAT command, shown on the map for a few seconds. */
    @State private var remoteNote: String?
    @AppStorage("viewOnly") private var viewOnly = ""
    @AppStorage("layerLabels") private var layerLabels: StationLabels = .callsign
    // Boundary and road switches (read through ReferenceSettings; declared here so the map redraws when they change).
    @AppStorage("ref_states") private var refStates = true
    @AppStorage("ref_counties") private var refCounties = true
    @AppStorage("ref_interstates") private var refInterstates = true
    @AppStorage("ref_usHighways") private var refUSHighways = true
    @AppStorage("ref_stateRoads") private var refStateRoads = false
    @AppStorage("ref_countyRoads") private var refCountyRoads = false
    @AppStorage("refSource") private var refSource = ReferenceSource.online.rawValue
    @ObservedObject private var referenceStore = ReferenceStore.shared
    /** The spot shown in "About this place" (right-click or press and hold on the map). */
    @State private var aboutPlace: PlaceQuery?
    @AppStorage("layerDF") private var layerDF = true
    @AppStorage("layerHorizons") private var layerHorizons = false
    @AppStorage("layerAmbiguity") private var layerAmbiguity = true
    @AppStorage("layerShapes") private var layerShapes = true
    @AppStorage("layerPathsRF") private var layerPathsRF = false
    @AppStorage("radarOpacity") private var radarOpacity = 0.0
    @AppStorage("nicknames") private var nicknameStore = ""
    @AppStorage("pathStations") private var pathStore = ""
    @ObservedObject private var extras = MapExtras.shared
    @State private var showGoTo = false
    @State private var goToText = ""
    @State private var goToProblem = false
    @State private var showMultiTrack = false
    @State private var showOfflineMaps = false
    @State private var toolPath: [ToolPage] = []
    @State private var tick = 0
    @State private var announcementSelection = ""
    @State private var unread = 0
    #if os(iOS)
    /** Tabs opened so far (their pages stay alive) and whether the keyboard is up (the tab bar hides). */
    @State private var visitedTabs: Set<Int> = []
    @State private var keyboardShown = false
    #endif
    @AppStorage("notifyMessages") private var notify = true
    @ObservedObject private var notifier = MessageNotifier.shared

    var body: some View {
        if let core = model.core {
            VStack(spacing: 0) {
                // Above the other tabs only Connect/Disconnect and the status; the callsign, server, port,
                // messaging and station profiles are on the Settings tab, and the Map tab has its own panel.
                if tab != 0 && tab != 6 { connectionBar.padding([.horizontal, .top], 12).padding(.bottom, 8) }
                #if os(macOS)
                TabView(selection: $tab) {
                    ForEach(AppTab.all) { item in
                        tabPage(item.tag, core: core)
                            .tabItem { Label(item.title, systemImage: item.icon) }
                            .badge(tabBadge(item.tag))
                            .tag(item.tag)
                    }
                }
                #else
                // On iPhone and iPad our own tab bar, so all seven tabs show (scrolling only when the screen is
                // too narrow) instead of four and a More list. Each page stays alive once opened, like a TabView.
                ZStack {
                    ForEach(AppTab.all) { item in
                        if visitedTabs.contains(item.tag) || tab == item.tag {
                            tabPage(item.tag, core: core)
                                .opacity(tab == item.tag ? 1 : 0)
                                .allowsHitTesting(tab == item.tag)
                                .accessibilityHidden(tab != item.tag)
                        }
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !keyboardShown { AppTabBar(selection: $tab, badge: tabBadge) }
                }
                .onChange(of: tab, initial: true) { _, selected in visitedTabs.insert(selected) }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                    keyboardShown = true
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                    keyboardShown = false
                }
                #endif
            }
            .onAppear {
                if notify && !Tour.enabled { MessageNotifier.shared.requestAuthorization() }
            }
            .task(id: restoreStationMinutes) {
                let cached = (try? await core.recentArchivedStations(minutes: Int32(restoreStationMinutes))) ?? []
                if !Task.isCancelled { restoredStations = cached }
            }
            .sheet(isPresented: $showOfflineMaps) {
                OfflineMapsView()
            }
            .sheet(item: $releasePage) { page in
                ReleaseView(page: page)
            }
            .sheet(isPresented: $showMultiTrack) {
                MultiTrackView(stations: model.stations, tracks: model.tracks, preset: tilePreset)
            }
            .onAppear {
                SatellitesView.loadAtLaunch(core: core)
                #if os(iOS)
                BackgroundKeeper.shared.gps = gps
                BackgroundKeeper.shared.settingsChanged()
                #endif
                DispatchQueue.global(qos: .utility).async { TileCache.prune(maxBytes: TileCache.budgetBytes) }
                startBeaconGPSIfNeeded()
                refreshSavedPasscode()
                if !Tour.enabled { try? PortableSettingsDisk.saveCurrent() }
                scheduleAutoConnect()
                startTour()
            }
            .onChange(of: callsign) { _, _ in refreshSavedPasscode() }
            .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
                if !Tour.enabled { PortableSettingsDisk.scheduleSave() }
            }
            .onChange(of: center.latitude) { _, _ in
                savedLatitude = center.latitude
                savedLongitude = center.longitude
            }
            .onChange(of: tab) { _, selected in
                if selected == 1 { clearUnread() }
            }
            .onChange(of: notifier.openConversation) { _, sender in
                if let sender {
                    openChat(with: sender)
                    notifier.openConversation = nil
                }
            }
            .task {
                while !Task.isCancelled {
                    handle(model.refresh())
                    let station = normalizedCallsign(callsign)
                    core.setStation(callsign: station)
                    #if os(macOS)
                    ExternalGps.shared.tick(core: core, gps: gps)
                    MainWindow.keepTitle()
                    #endif
                    VirtualRig.shared.apply()
                    followTrackedStation()
                    if Tour.enabled { gps.tourFix() }
                    let here = gps.latest?.coordinate ?? BeaconSync.fixedCoordinate()
                    core.setOwnPosition(latitude: here?.latitude ?? 0, longitude: here?.longitude ?? 0,
                                        altitudeMeters: gps.latest.map { $0.verticalAccuracy >= 0 ? $0.altitude : .nan } ?? .nan,
                                        valid: here != nil)
                    BeaconSync.apply(core: core, gps: gps)
                    PortStore.apply(core: core)
                    if tick % 30 == 0 { displayClock = Date() }
                    ReportsSync.apply(core: core, account: normalizedCallsign(callsign), internetRunning: model.running)
                    WeatherStation.shared.tick(core: core)
                    AnsrvrKeepalive.tick(core: core, account: station)
                    WatchAlerts.shared.tick(stations: model.stations, origin: origin.coordinate)
                    #if os(iOS)
                    WatchCompanion.shared.tick(core: core, account: station, canSend: enableSending && model.running,
                                               connection: model.status, stations: model.stations,
                                               origin: origin.coordinate, revision: model.revision)
                    #endif
                    TrackLogger.shared.tick(tracks: model.tracks, own: gps.latest, ownCall: station)
                    warnings.updateAprs(bulletins: model.bulletins.map {
                        AprsBulletinText(sender: $0.sender, destination: $0.destination, text: $0.text)
                    })
                    if tick % 5 == 0 { extras.updateSatellites(core: core, observer: origin.coordinate) }
                    tick += 1
                    warnings.refreshIfNeeded(enabled: nwsEnabled, location: origin.coordinate,
                                             reachMeters: Double(max(rangeCenter, rangeGPS)) * 1609.344)
                    model.updateCoverage(coverageAreas, watch: watchCalls)
                    if let due = autoConnectAt, Date() >= due {
                        autoConnectAt = nil
                        if !model.running, !deliberatelyDisconnected {

                            connect()
                        }
                    }
                    do {
                        try await Task.sleep(for: .seconds(1))
                    } catch {
                        return
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .aprserjiRemote)) { note in
                if let action = note.object as? RemoteAction { handleRemote(action, core: core) }
            }
            .onReceive(TourDirector.shared.$scene) { scene in
                guard let scene, scene.name != "done" else { return }
                tab = scene.tab
                withAnimation(.snappy) { showMapControls = scene.mapControls }
                stationPath = scene.station.map { [$0] } ?? []
                if let peer = scene.recipient { recipient = peer }
                toolPath = scene.tool.map { [$0] } ?? []
                showMultiTrack = scene.multiTrack
            }
            .onChange(of: followGPS) { _, following in
                if following, trackedCall != nil { stopTracking() }
            }
            .onAppear { keepScreenOn(scenePhase == .active) }
            .onChange(of: scenePhase) { _, phase in
                keepScreenOn(phase == .active)
                if phase == .background {
                    #if os(iOS)
                    // GPS keeps running only while Run in background or Keep running when locked keeps the app going.
                    if !BackgroundKeeper.shared.enteredBackground() { gps.stop() }
                    #else
                    gps.stop()
                    #endif
                    if !Tour.enabled { try? PortableSettingsDisk.saveCurrent() }
                }
                if phase == .active {
                    #if os(iOS)
                    BackgroundKeeper.shared.becameActive()
                    #endif
                    startBeaconGPSIfNeeded()
                }
                if phase == .active && tab == 1 { clearUnread() }
            }
            .fileExporter(isPresented: $savingStationProfile, document: stationProfile, contentType: .xml,
                          defaultFilename: "\(normalizedCallsign(callsign).isEmpty ? "APRSERJi" : normalizedCallsign(callsign)) station profile.xml") { result in
                switch result {
                case .success: legacyImportStatus = "Station profile saved. Import it here or in APRSIS32 to load it."
                case .failure(let error): legacyImportStatus = "Couldn't save the station profile: \(error.localizedDescription)"
                }
            }
            .fileImporter(isPresented: $importingLegacyStation, allowedContentTypes: [.xml]) { result in
                do {
                    // Disconnect, load the profile, then connect with it.
                    let profile = try LegacyStationProfile.read(result.get())
                    cancelAutoConnect()
                    if model.running { model.disconnect() }
                    deliberatelyDisconnected = true
                    callsign = profile.callsign
                    enableSending = !profile.passcode.isEmpty || profile.messaging
                    passcode = profile.passcode
                    if let endpoint = profile.endpoint {
                        server = endpoint.host
                        port = String(endpoint.port)
                    }
                    if let location = profile.coordinates {
                        UserDefaults.standard.set(String(location.latitude), forKey: "beaconLatitude")
                        UserDefaults.standard.set(String(location.longitude), forKey: "beaconLongitude")
                        UserDefaults.standard.set(location.altitude.map { String($0) } ?? "", forKey: "fixedAltitudeMeters")
                        followGPS = false
                        center = CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude)
                        focus = MapFocus(callsign: "", coordinate: center)
                    }
                    let account = normalizedCallsign(profile.callsign)
                    if enableSending && !PortableSettings.validPasscode(profile.passcode)
                        && PortableSettingsDisk.load(for: account) == nil {
                        legacyImportStatus = "Station settings loaded. Enter the APRS-IS passcode for \(account), then Connect."
                    } else {
                        legacyImportStatus = "Station settings loaded. Connecting as \(account)."
                        // Connect on the next turn, once the imported settings are in place.
                        Task { @MainActor in
                            connect()
                            if !model.running { legacyImportStatus = "Station settings loaded, but couldn't connect. Check them, then Connect." }
                        }
                    }
                } catch {
                    legacyImportStatus = error.localizedDescription
                }
            }
            .alert("Check connection settings", isPresented: $validationError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Enter a valid callsign, server and TCP port. For two-way messaging, enter your APRS-IS passcode.")
            }
        } else {
            ContentUnavailableView {
                Label("Chat storage unavailable", systemImage: "externaldrive.badge.exclamationmark")
            } description: {
                Text("APRSERJi could not open its local chat database.")
            } actions: {
                Button("Retry") { model.retryStartup() }
            }
        }
    }

    /** The page for a tab (tags: 0 Map, 2 Stations, 1 Messages, 4 Bulletins, 6 Settings, 3 Setup, 5 Tools). */
    @ViewBuilder private func tabPage(_ tag: Int, core: AppleAprs) -> some View {
        switch tag {
        case 0:
            stationMap
        case 2:
            StationListView(stations: displayedStations, origin: origin.coordinate, originLabel: origin.label,
                            connected: model.running,
                            onMessage: { openChat(with: $0) },
                            onShowOnMap: { station in
                                followGPS = false
                                focus = MapFocus(callsign: station.callsign, coordinate: station.coordinate)
                                selectedStation = station.callsign
                                tab = 0
                            },
                            telemetry: model.telemetry,
                            path: $stationPath)
        case 1:
            ChatView(core: core, account: normalizedCallsign(callsign), revision: model.revision,
                     onAnnouncements: { announcementSelection = ""; tab = 4 },
                     onHotg: { announcementSelection = "HOTG"; tab = 4 },
                     transportError: model.chatError, recipient: $recipient, myPosition: gps.latest?.coordinate)
        case 4:
            BulletinsView(core: core, account: normalizedCallsign(callsign), bulletins: model.bulletins,
                          revision: model.revision, warnings: warnings, selectedGroup: $announcementSelection)
        case 6:
            ScrollView { connectionSettings.frame(maxWidth: 640, alignment: .leading) }
        case 3:
            SetupView(core: core, mapCenter: center, gps: gps, releasePage: $releasePage,
                      disconnected: !model.running, onPortableImport: applyPortableSettings)
        case 5:
            ToolsView(core: core, stations: model.stations, origin: origin.coordinate, originLabel: origin.label,
                      mapCenter: center, myPosition: gps.latest?.coordinate ?? BeaconSync.fixedCoordinate(),
                      telemetry: model.telemetry,
                      onShowOnMap: { coordinate, call in
                          followGPS = false
                          focus = MapFocus(callsign: call ?? "", coordinate: coordinate)
                          if let call { selectedStation = call }
                          tab = 0
                      },
                      onMessage: { openChat(with: $0) },
                      onMultiTrack: { showMultiTrack = true },
                      path: $toolPath)
        default:
            EmptyView()
        }
    }

    /** Unread messages on Messages, NWS alerts for your location on Bulletins. */
    private func tabBadge(_ tag: Int) -> Int {
        switch tag {
        case 1: return unread
        case 4: return warnings.atLocation.count
        default: return 0
        }
    }

    /** Connect or Disconnect with the status, above every tab but Map and Settings. */
    private var connectionBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button(model.running ? "Disconnect" : "Connect") {
                    cancelAutoConnect()
                    if model.running {
                        deliberatelyDisconnected = true
                        model.disconnect()
                    } else {
                        connect()
                    }
                }
                Text(model.status).accessibilityIdentifier("connectionStatus")
                if model.running {
                    Text(coverageText).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if !enableSending && !model.running {
                    Text("Receive only").foregroundStyle(.secondary)
                }
            }
            autoConnectNotice
        }
    }

    /**
     * The connect row of Map Settings and the Settings tab: Connect or Disconnect with the status, then the GPS switch, then the Auto connect
     * switch with its delay (the live countdown while it runs; click the countdown to pause or resume it).
     * On a narrow screen the switches move to a second line.
     */
    private var connectionSwitchesBar: some View {
        let connectPart = HStack(spacing: 8) {
            Button(model.running ? "Disconnect" : "Connect") {
                cancelAutoConnect()
                if model.running {
                    deliberatelyDisconnected = true
                    model.disconnect()
                } else {
                    connect()
                }
            }
            Text(model.status).accessibilityIdentifier("connectionStatus")
        }
        let switches = HStack(spacing: 14) {
            Toggle("GPS", isOn: Binding(get: { gps.tracking }, set: { setGPS($0) }))
                .help(gps.tracking ? "Stop GPS" : "Start GPS")
            HStack(spacing: 4) {
                Toggle("Auto connect", isOn: Binding(get: { autoConnectEnabled }, set: { setAutoConnect($0) }))
                    .help("Connect on its own at launch, after the countdown")
                autoConnectDelay
            }
        }
        .toggleStyle(.switch)
        .fixedSize()
        return VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { connectPart; switches; Spacer(minLength: 0) }
                VStack(alignment: .leading, spacing: 6) { connectPart; switches }
            }
            if model.running {
                Text(coverageText).font(.caption).foregroundStyle(.secondary)
            } else if !enableSending {
                Text("Receive only").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /** "in 15 s" to choose the delay, or the seconds left while the countdown runs (click to pause or resume). */
    @ViewBuilder private var autoConnectDelay: some View {
        if !model.running, autoConnectAt != nil || autoConnectPaused != nil {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Button(action: toggleAutoConnectPause) {
                    if let remaining = autoConnectPaused {
                        Text("paused at \(Int(remaining.rounded(.up))) s")
                    } else if let due = autoConnectAt {
                        Text("in \(max(0, Int(due.timeIntervalSince(context.date).rounded(.up)))) s")
                            .monospacedDigit()
                    }
                }
                .buttonStyle(.borderless)
                .foregroundStyle(autoConnectPaused == nil ? Color.accentColor : Color.orange)
                .help(autoConnectPaused == nil ? "Pause the countdown" : "Resume the countdown")
            }
        } else {
            Picker("in", selection: $autoConnectSeconds) {
                ForEach([5, 10, 15, 30, 60, 120], id: \.self) { Text("\($0) s").tag($0) }
            }
            .pickerStyle(.menu)
            .fixedSize()
            .disabled(!autoConnectEnabled)
            .help("Seconds to wait before connecting")
        }
    }

    /** Turning Auto connect on while disconnected starts the countdown now; turning it off stops it. */
    private func setAutoConnect(_ on: Bool) {
        autoConnectEnabled = on
        guard on else { cancelAutoConnect(); return }
        deliberatelyDisconnected = false
        autoConnectChecked = false
        scheduleAutoConnect()
    }

    #if os(iOS)
    /** Run in background and Keep running when locked (Settings tab, iPhone and iPad). */
    private var backgroundSwitches: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Run in background", isOn: $runInBackground)
            Toggle("Keep running when locked", isOn: $keepRunningWhenLocked)
            Text("Keeps the APRS-IS connection, beaconing and message notifications going when you switch to another app or lock the screen. iOS shows the blue location indicator meanwhile, and it uses more battery. Telling a lock from switching apps needs a passcode on this device.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onChange(of: runInBackground) { _, _ in BackgroundKeeper.shared.settingsChanged() }
        .onChange(of: keepRunningWhenLocked) { _, _ in BackgroundKeeper.shared.settingsChanged() }
    }
    #endif

    /** The callsign, server, port, messaging and passcode, the connect row and the station profiles (Settings tab). */
    private var connectionSettings: some View {
        VStack(spacing: 10) {
            connectionFields
            connectionSwitchesBar
            #if os(iOS)
            backgroundSwitches
            #endif
            Divider()
            Button("Save APRSERJi station profile…") { exportStationProfile() }
            Button("Import APRSIS32 station profile…") { importingLegacyStation = true }
            if let legacyImportStatus {
                Text(legacyImportStatus).font(.caption).foregroundStyle(.secondary)
            }
            loginReplyLine
        }
        .padding([.horizontal, .top])
    }

    /** The server's answer to the login, red when it didn't verify the passcode. */
    @ViewBuilder private var loginReplyLine: some View {
        if let reply = model.loginReply {
            let unverified = reply.localizedCaseInsensitiveContains("unverified")
            Text(unverified && enableSending
                 ? "Server did not accept the passcode: \(reply)"
                 : "Server: \(reply)")
                .font(.caption)
                .foregroundStyle(unverified && enableSending ? Color.red : Color.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
    }

    /** Callsign, server, port, messaging and passcode: on the Settings tab and in the map's settings panel. */
    private var connectionFields: some View {
            Grid(alignment: .leading) {
                GridRow {
                    Text("Callsign")
                    TextField("Your callsign", text: $callsign)
                }
                GridRow {
                    Text("Server")
                    HStack {
                        TextField("APRS-IS host", text: $server)
                        if !serverPresets.isEmpty {
                            Menu("Servers") {
                                ForEach(serverPresets) { preset in
                                    Button(preset.name) {
                                        server = preset.host
                                        port = String(preset.port)
                                    }
                                }
                            }
                        }
                    }
                }
                GridRow {
                    Text("Port")
                    TextField("APRS-IS port", text: $port)
                }
                GridRow {
                    Text("Messaging")
                    Toggle("Enable sending", isOn: $enableSending)
                }
                if enableSending {
                    GridRow {
                        Text("Passcode")
                        HStack {
                            SecureField(hasSavedPasscode ? "Saved in settings.toml (type to replace)" : "APRS-IS passcode",
                                        text: $passcode)
                                .onSubmit(saveTypedPasscode)
                            if !passcode.isEmpty {
                                Button("Save", action: saveTypedPasscode)
                            }
                            if hasSavedPasscode {
                                Button("Forget") {
                                    try? PortableSettingsDisk.save(passcode: nil)
                                    refreshSavedPasscode()
                                }
                            }
                        }
                    }
                }
            }
            .textFieldStyle(.roundedBorder)
            .disabled(model.running)
    }

    private var stationMap: some View {
        OSMMap(preset: tilePreset, stations: mapStations, track: gps.track,
               follow: gps.tracking && followGPS, focus: focus, layers: mapLayers,
               origin: origin.coordinate, originLabel: origin.label,
               onDetails: { callsign in
                   stationPath = [callsign]
                   tab = 2
               },
               onMessage: { openChat(with: $0) },
               center: $center, selectedStation: $selectedStation, calloutPoint: $calloutPoint, group: $mapGroup,
               onAboutPlace: { aboutPlace = PlaceQuery(coordinate: $0) }, zoom: mapZoom,
               tileTemplate: tilePreset == .custom ? customTileURL : nil,
               tileNetworkAllowed: mapOnlineEnabled && !offlineTilesOnly)
            .overlay { stationBubble }
            .overlay { groupList }
            .sheet(item: $aboutPlace) { PlaceInfoView(query: $0) }
            .overlay(alignment: .bottomTrailing) { MapCredits(custom: tilePreset == .custom) }
            .overlay(alignment: .top) { mapOverlay }
            .overlay {
                if extras.measureA != nil && extras.measureB == nil {
                    Image(systemName: "plus").font(.title2.weight(.light)).foregroundStyle(.blue).allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if let a = extras.measureA {
                    let b = extras.measureB ?? center
                    Text("A→\(extras.measureB == nil ? "center" : "B"): \(Units.distance(Geo.distance(a, b), metric: UserDefaults.standard.bool(forKey: "useMetric"))) at \(Int(Geo.bearing(from: a, to: b).rounded()))° \(Units.compass(Geo.bearing(from: a, to: b)))")
                        .font(.callout.monospacedDigit())
                        .padding(6)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                        .padding(8)
                }
            }
            .overlay(alignment: .bottom) { remoteBanner }
            .alert("Go to", isPresented: $showGoTo) {
                TextField("41.5, -88.1 · EN51 · KC9KKO-9", text: $goToText)
                Button("Go") { goTo() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Enter decimal latitude and longitude, a grid square, or a callsign on the map.")
            }
            .alert("Couldn't find that", isPresented: $goToProblem) { Button("OK", role: .cancel) {} }
            .sheet(isPresented: Binding(get: { whoIsCallsign != nil }, set: { if !$0 { whoIsCallsign = nil } })) {
                WhoIsView(callsign: whoIsCallsign ?? "")
            }
        // Station details, zoom and messaging live in the map's station bubble.
    }

    /**
     * The selected station's information bubble, pinned to its marker. It opens above the marker, or below
     * when the marker is near the top, and slides sideways to stay inside the map.
     */
    @ViewBuilder private var stationBubble: some View {
        if let point = calloutPoint, let callsign = selectedStation,
           let station = displayedStations.first(where: { $0.callsign == callsign }) {
            GeometryReader { geo in
                let half: CGFloat = 145
                let x = min(max(point.x, half + 8), max(half + 8, geo.size.width - half - 8))
                let above = point.y > 300
                let bubble = CalloutBubble(pointsDown: above, pointerOffset: point.x - x) {
                    StationCallout(
                        station: station, origin: origin.coordinate, originLabel: origin.label,
                        onZoom: { focus = MapFocus(callsign: callsign, coordinate: station.coordinate, meters: 3_000) },
                        onDetails: {
                            stationPath = [callsign]
                            tab = 2
                        },
                        onMessage: { openChat(with: callsign) },
                        onWhoIs: { whoIsCallsign = station.owner ?? callsign },
                        onClose: { selectedStation = nil })
                }
                .fixedSize()
                if above {
                    // The marker's pin is about 40 points tall; the pointer sits just above its head.
                    bubble.frame(width: geo.size.width, height: max(0, point.y - 40), alignment: .bottom)
                        .offset(x: x - geo.size.width / 2)
                } else {
                    bubble.frame(width: geo.size.width, alignment: .top)
                        .offset(x: x - geo.size.width / 2, y: point.y + 6)
                }
            }
        }
    }

    /** The stations in a group marker the user clicked: pick one for its bubble, or zoom in to separate them. */
    @ViewBuilder private var groupList: some View {
        if let group = mapGroup {
            GeometryReader { geo in
                let half: CGFloat = 130
                let x = min(max(group.point.x, half + 8), max(half + 8, geo.size.width - half - 8))
                let above = group.point.y > 300
                let list = CalloutBubble(pointsDown: above, pointerOffset: group.point.x - x) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(group.stations.count == 1 ? "1 station" : "\(group.stations.count) stations").font(.headline)
                            Spacer()
                            Button {
                                let coordinates = group.coordinates
                                mapGroup = nil
                                zoomToFit(coordinates)
                            } label: { Image(systemName: "plus.magnifyingglass") }
                            .buttonStyle(.borderless)
                            .help("Zoom in to show these stations (or click the group)")
                            Button { mapGroup = nil } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.borderless)
                                .foregroundStyle(.secondary)
                                .help("Close")
                        }
                        ScrollView {
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(group.stations) { station in
                                    Button {
                                        mapGroup = nil
                                        followGPS = false
                                        if station.callsign.isEmpty {
                                            // My location: zoom in close enough that it shows on its own.
                                            focus = MapFocus(callsign: "", coordinate: station.coordinate, meters: 800)
                                        } else {
                                            selectedStation = station.callsign
                                            focus = MapFocus(callsign: station.callsign, coordinate: station.coordinate)
                                        }
                                    } label: {
                                        HStack(spacing: 8) {
                                            AprsSymbolImage(name: station.image)
                                                .frame(width: 18)
                                                .foregroundStyle(station.watched ? Color.yellow
                                                                 : station.callsign.isEmpty ? Color.blue : Color.accentColor)
                                            Text(station.title).lineLimit(1)
                                            Spacer(minLength: 0)
                                        }
                                        .contentShape(Rectangle())
                                        .padding(.vertical, 3)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .frame(maxHeight: 220)
                    }
                    .frame(width: 2 * half - 20)
                }
                .fixedSize()
                if above {
                    list.frame(width: geo.size.width, height: max(0, group.point.y - 40), alignment: .bottom)
                        .offset(x: x - geo.size.width / 2)
                } else {
                    list.frame(width: geo.size.width, alignment: .top)
                        .offset(x: x - geo.size.width / 2, y: group.point.y + 6)
                }
            }
        }
    }

    /** Zooms the map to fit these positions, with some room around them. */
    private func zoomToFit(_ coordinates: [CLLocationCoordinate2D]) {
        guard let first = coordinates.first else { return }
        var south = first.latitude, north = first.latitude, west = first.longitude, east = first.longitude
        for c in coordinates {
            south = min(south, c.latitude); north = max(north, c.latitude)
            west = min(west, c.longitude); east = max(east, c.longitude)
        }
        let middle = CLLocationCoordinate2D(latitude: (south + north) / 2, longitude: (west + east) / 2)
        let meters = max(300, Geo.distance(CLLocationCoordinate2D(latitude: south, longitude: west),
                                           CLLocationCoordinate2D(latitude: north, longitude: east)) * 1.4)
        followGPS = false
        focus = MapFocus(callsign: "", coordinate: middle, meters: meters)
    }

    /** A slim status bar floating over the map; the full controls open as a panel beneath it. */
    private var mapOverlay: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Circle().fill(statusColor).frame(width: 9, height: 9)
                Text(model.status).font(.callout.bold())
                    .help("Connection status" + Self.resetHint)
                Text("· \(mapStations.count) on map").font(.callout).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Button { setGPS(!gps.tracking) } label: {
                    Image(systemName: gps.tracking ? "location.fill" : "location")
                }
                .help(gps.tracking ? "Stop GPS" : "Start GPS")
                if gps.tracking {
                    Toggle(isOn: $followGPS) { Image(systemName: "scope") }
                        .toggleStyle(.button)
                        .help("Follow GPS")
                }
                Menu {
                    Button("Go to place, grid or callsign…") { showGoTo = true }
                    Button("Offline maps") { showOfflineMaps = true }
                    Divider()
                    Button("Check for updates") { releasePage = .updates }
                    Button("About APRSERJi") { releasePage = .about }
                    Divider()
                    Button("Measure: set A at map center") { extras.measureA = center; extras.measureB = nil }
                    if extras.measureA != nil {
                        Button("Measure: set B at map center") { extras.measureB = center }
                        Button("Clear measurement") { extras.measureA = nil; extras.measureB = nil }
                    }
                    Divider()
                    Button("MultiTrack…") { showMultiTrack = true }
                    Button("Clear received stations and objects") {
                        stationDisplayClearedAtMillis = Date().timeIntervalSince1970 * 1000
                        selectedStation = nil
                        stationPath = []
                    }
                    .help("Hide older reports from the map and station list while retaining their history.")
                    Toggle("Weather radar", isOn: Binding(get: { radarOpacity > 0 }, set: { radarOpacity = $0 ? 0.5 : 0 }))
                } label: {
                    Image(systemName: "location.magnifyingglass")
                }
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Go to, measure, MultiTrack, radar")
                Button { withAnimation(.snappy) { showMapControls.toggle() } } label: {
                    Image(systemName: showMapControls ? "chevron.up" : "slider.horizontal.3")
                }
                .help(showMapControls ? "Hide settings" : "Connection and map settings" + Self.resetHint)
            }
            .buttonStyle(.borderless)
            if !showMapControls { autoConnectNotice }
            if showMapControls {
                Divider()
                // The app's name, version and build, at the top of Map Settings (outside the scroll view so it always shows).
                Text(AppInfo.versionLine)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                // Scrolls only when the window is too short to show every setting. One scroll view, sized to
                // its content: switching between a plain and a scrolling copy (ViewThatFits) rebuilt the text
                // fields when the keyboard appeared on an iPhone in portrait, so the keyboard closed at once.
                ScrollView {
                    mapControls
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { mapControlsHeight = $0 }
                }
                .frame(maxHeight: mapControlsHeight > 0 ? mapControlsHeight : nil)
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: 640)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .shadow(radius: 3, y: 1)
        .padding(10)
    }

    private var mapControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            connectionFields
            connectionSwitchesBar
            loginReplyLine
            Divider()
            HStack {
                Picker("Tiles", selection: $tilePreset) {
                    ForEach(TilePreset.allCases) { preset in Text(preset.rawValue).tag(preset) }
                }
                .pickerStyle(.menu)
                .fixedSize()
                Menu {
                    Toggle("Paths of travel", isOn: $layerTracks)
                    Toggle("Dead reckoning", isOn: $layerDeadReckoning)
                    Toggle("PHG coverage", isOn: $layerCoverage)
                    Toggle("Range rings", isOn: $layerRings)
                    Toggle("NWS warnings", isOn: $nwsEnabled)
                    Divider()
                    Picker("Station labels", selection: $layerLabels) {
                        ForEach(StationLabels.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Divider()
                    ReferenceLayerToggles()
                } label: {
                    Label("Layers", systemImage: "square.3.layers.3d")
                }
                .fixedSize()
            }
            .toggleStyle(.button)
            rangeSettings.padding(.horizontal, -16)
            ViewSettingsRow(appliedWatch: model.watch, connected: model.running,
                            onApplyWatch: { model.updateCoverage(coverageAreas, watch: watchCalls, force: true) })
                .padding(.horizontal, -16)
            if let status = gps.status {
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /** Tracks, coverage, dead reckoning, range rings and NWS polygons for the map. */
    private var mapLayers: MapLayers {
        var layers = MapLayers()
        layers.tracks = model.tracks
        layers.showTracks = layerTracks
        layers.showCoverage = layerCoverage
        layers.showDeadReckoning = layerDeadReckoning
        if layerRings {
            layers.ringCenter = origin.coordinate
            layers.ringRadii = (1...max(1, ringCount)).map { Double($0) * ringSpacing * 1609.344 }
        }
        layers.alerts = nwsEnabled ? warnings.mapped + warnings.aprsMapped : []
        layers.watched = watchCalls
        layers.labels = layerLabels
        layers.nicknames = Nicknames.load(nicknameStore)
        var paths = Set(pathStore.split(separator: ",").map(String.init))
        if let selected = selectedStation { paths.insert(selected) }
        if layerPathsRF { for s in mapStations where s.heardOnRadio { paths.insert(s.callsign) } }
        layers.pathStations = paths
        layers.showDF = layerDF
        layers.showHorizons = layerHorizons
        layers.showAmbiguity = layerAmbiguity
        layers.showShapes = layerShapes
        layers.radarOpacity = radarOpacity
        layers.reference = ReferenceSettings.load(revision: referenceStore.revision)
        extras.apply(to: &layers, metric: UserDefaults.standard.bool(forKey: "useMetric"))
        return layers
    }

    /** Hover reminder of the Mac's reset-window shortcut. */
    private static var resetHint: String {
        #if os(macOS)
        return " · Reset window size: ⌥⌘0"
        #else
        return ""
        #endif
    }

    private var statusColor: Color {
        switch model.status {
        case "Verified": return .green
        case "Receiving": return .blue
        case "Disconnected": return .gray
        default: return .orange
        }
    }

    static func savedCenter() -> CLLocationCoordinate2D {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: "mapLatitude") != nil else { return CLLocationCoordinate2D(latitude: 42.36, longitude: -71.06) }
        return CLLocationCoordinate2D(latitude: defaults.double(forKey: "mapLatitude"),
                                      longitude: defaults.double(forKey: "mapLongitude"))
    }

    /** The View settings, saved across restarts. */
    private var viewFilter: ViewFilter {
        ViewFilter(stations: viewStations, weather: viewWeather, objects: viewObjects, source: viewSource,
                   maxAgeMinutes: viewMaxAgeMinutes, maxMiles: viewMaxMiles, movingOnly: viewMovingOnly,
                   hideInfrastructure: viewHideInfrastructure, watched: watchCalls, only: viewOnly)
    }

    private var displayedStations: [StationDetail] {
        let live = Set(model.stations.map(\.callsign))
        let cutoff = displayClock.addingTimeInterval(-Double(restoreStationMinutes) * 60)
        let cached = restoreStationMinutes > 0
            ? restoredStations.filter { !live.contains($0.callsign) && $0.heardAt >= cutoff }
            : []
        return (model.stations + cached).filter { Double($0.heardAtMillis) > stationDisplayClearedAtMillis }
    }

    private var mapStations: [StationDetail] {
        let filter = viewFilter
        let here = origin.coordinate
        let now = Date()
        return displayedStations.filter { filter.includes($0, origin: here, now: now) }
    }

    /** Distances in the station list are measured from your GPS fix, else the map center. */
    private var origin: (coordinate: CLLocationCoordinate2D, label: String) {
        if let fix = gps.latest { return (fix.coordinate, "your position") }
        return (center, "map center")
    }

    /**
     * Where to receive stations: around the current GPS fix, the last known GPS fix and the map center, each
     * with its own range from the Map page. A point within 50 miles of one already listed is merged into it,
     * keeping the larger range.
     */
    private var coverageAreas: [CoverageArea] {
        let candidates: [CoverageArea?] = [
            gps.latest.map { CoverageArea(name: "GPS", coordinate: $0.coordinate, radiusMiles: RangeSetting.clamp(rangeGPS)) },
            GPSTracker.lastKnown().map { CoverageArea(name: "last fix", coordinate: $0, radiusMiles: RangeSetting.clamp(rangeLastFix)) },
            CoverageArea(name: "map center", coordinate: center, radiusMiles: RangeSetting.clamp(rangeCenter)),
        ]
        var result: [CoverageArea] = []
        for area in candidates.compactMap({ $0 }) where CLLocationCoordinate2DIsValid(area.coordinate) {
            if let index = result.firstIndex(where: { Geo.distance($0.coordinate, area.coordinate) <= 80_467 }) {
                if area.radiusMiles > result[index].radiusMiles { result[index].radiusMiles = area.radiusMiles }
                result[index].name += " + " + area.name
            } else {
                result.append(area)
            }
        }
        return result
    }

    private var coverageText: String {
        "Receiving " + model.areas.map { "\($0.radiusMiles) mi around \($0.name)" }.joined(separator: " · ")
    }

    private var rangesChanged: Bool {
        model.running && coverageAreas.map(\.radiusMiles) != model.areas.map(\.radiusMiles)
    }

    private var rangeSettings: some View {
        // Scrolls sideways on a narrow iPhone screen instead of truncating the fields.
        ScrollView(.horizontal, showsIndicators: false) { rangeRow }
    }

    private var rangeRow: some View {
        HStack(spacing: 10) {
            Text("Range (mi)").font(.caption.bold())
            RangeField(label: "GPS", value: $rangeGPS)
            RangeField(label: "Last fix", value: $rangeLastFix)
            RangeField(label: "Map center", value: $rangeCenter)
            if model.running {
                Button("Apply") { model.updateCoverage(coverageAreas, watch: watchCalls, force: true) }
                    .disabled(!rangesChanged)
            } else {
                Text("Used when you connect").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal)
    }

    /** Every callsign fetched from anywhere: the Always show list plus a station tracked with MT. */
    private var watchCalls: [String] {
        let list = WatchList.parse(viewWatchList)
        guard let t = trackedCall, !list.contains(t) else { return list }
        return list + [t]
    }

    /** A heard station by callsign; "KC9XYZ" also finds "KC9XYZ-9" when there's no plain one. */
    private func station(named call: String) -> StationDetail? {
        let call = call.uppercased()
        return model.stations.first { $0.callsign == call } ?? model.stations.first { $0.callsign.hasPrefix(call + "-") }
    }

    /** MP, MZ, MT and MB from a CAT program. */
    private func handleRemote(_ action: RemoteAction, core: AppleAprs) {
        switch action {
        case .zoom(let steps):
            mapZoom = MapZoom(steps: steps)
        case .zoomTo(let call):
            if let s = station(named: call) {
                followGPS = false
                focus = MapFocus(callsign: s.callsign, coordinate: s.coordinate, meters: 3_000)
                selectedStation = s.callsign
            } else {
                note("\(call) hasn't been heard yet")
            }
        case .track(let call):
            if let call {
                trackedCall = call
                trackedCoordinate = nil
                followGPS = false
                note(station(named: call) == nil ? "Tracking \(call) — waiting to hear it" : "Tracking \(call)")
                followTrackedStation()
            } else {
                stopTracking()
            }
        case .beaconNow:
            core.beaconNow()
            note("Beacon sent")
        }
    }

    /** Keeps the map on a station tracked with MT, moving only when it reports a new position. */
    private func followTrackedStation() {
        guard let call = trackedCall, let s = station(named: call) else { return }
        let c = s.coordinate
        if let last = trackedCoordinate, abs(last.latitude - c.latitude) < 1e-6, abs(last.longitude - c.longitude) < 1e-6 { return }
        trackedCoordinate = c
        focus = MapFocus(callsign: s.callsign, coordinate: c)
    }

    private func stopTracking() {
        trackedCall = nil
        trackedCoordinate = nil
        VirtualRig.shared.stopTracking()
    }

    private func note(_ text: String) {
        remoteNote = text
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            if remoteNote == text { remoteNote = nil }
        }
    }

    /** "Tracking KC9XYZ-1" (with a stop button) and short notes about CAT commands. */
    @ViewBuilder private var remoteBanner: some View {
        if trackedCall != nil || remoteNote != nil {
            HStack(spacing: 8) {
                if let call = trackedCall {
                    Image(systemName: "scope")
                    Text(remoteNote ?? "Tracking \(call)")
                    Button { stopTracking() } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless)
                        .help("Stop tracking \(call)")
                } else if let remoteNote {
                    Text(remoteNote)
                }
            }
            .font(.callout)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.regularMaterial, in: Capsule())
            .padding(.bottom, 28)
        }
    }

    /** iPhone and iPad: the map stays on screen while APRSERJi is open (CarPlay can't show it). */
    private func keepScreenOn(_ active: Bool) {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = active
        #endif
    }

    private func goTo() {
        let text = goToText.trimmingCharacters(in: .whitespaces)
        if let station = model.stations.first(where: { $0.callsign == text.uppercased() }) {
            followGPS = false
            focus = MapFocus(callsign: station.callsign, coordinate: station.coordinate)
            selectedStation = station.callsign
        } else if let point = Geo.parse(text) {
            followGPS = false
            focus = MapFocus(callsign: "", coordinate: point, meters: 20_000)
        } else {
            goToProblem = true
        }
    }

    private func openChat(with callsign: String) {
        recipient = callsign
        tab = 1
        clearUnread()
    }

    private func clearUnread() {
        unread = 0
        MessageNotifier.shared.setBadge(0)
    }

    private func handle(_ alerts: [IncomingAlert]) {
        guard !alerts.isEmpty else { return }
        let viewing = scenePhase == .active && tab == 1
        for alert in alerts {
            let open = viewing && normalizedCallsign(recipient) == alert.sender
            if !open { unread += 1 }
            if notify && !open { MessageNotifier.shared.post(sender: alert.sender, text: alert.text) }
        }
        MessageNotifier.shared.setBadge(unread)
    }

    /** Screenshot tour: stand at Goose Lake Prairie, connect to tour.sh's demo server and start the walk-through. */
    private func startTour() {
        guard Tour.enabled, !model.running else { return }
        autoConnectChecked = true
        #if os(macOS)
        // Fill the screen (keeping the menu bar, Dock and title bar visible) so the screenshots are full size.
        if let window = NSApp.windows.first(where: { $0.canBecomeMain }), let screen = window.screen ?? NSScreen.main {
            window.setFrame(screen.visibleFrame, display: true, animate: false)
        }
        #endif
        // Beacon from the demo spot. (Set here: a launch argument can't carry a value starting with "-".)
        UserDefaults.standard.set(String(Tour.coordinate.latitude), forKey: "beaconLatitude")
        UserDefaults.standard.set(String(Tour.coordinate.longitude), forKey: "beaconLongitude")
        center = Tour.coordinate
        followGPS = false
        focus = MapFocus(callsign: "", coordinate: Tour.coordinate, meters: 30_000)
        gps.tourFix()
        let account = normalizedCallsign(callsign)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            _ = model.connect(account: account, passcode: Tour.passcode(account), host: Tour.server, port: Tour.port,
                              areas: coverageAreas, watch: watchCalls)
        }
        // A message of our own, so Messages shows delivery and acknowledgment.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
            guard let core = model.core else { return }
            Task { try? await core.enqueue(account: account, peer: "N0DEMO-9", body: "Sounds good. See you at the visitor center, 73") }
        }
        TourDirector.shared.start()
    }

    /** Once per launch: with Auto connect on, a valid callsign and a passcode saved, connect after the countdown. */
    private func scheduleAutoConnect() {
        guard StationStartup.shouldAttemptLogin(autoConnect: autoConnectEnabled, checked: autoConnectChecked,
                                                touring: Tour.enabled, disconnected: deliberatelyDisconnected) else { return }
        autoConnectChecked = true
        let account = normalizedCallsign(callsign)
        guard !model.running, AprsProtocol.shared.validCallsign(value: account),
              PortableSettingsDisk.load(for: account) != nil ||
              (!enableSending && UserDefaults.standard.object(forKey: "aprsISDeliberatelyDisconnected") != nil)
              else { return }
        autoConnectAt = Date().addingTimeInterval(TimeInterval(max(1, autoConnectSeconds)))
    }

    /**
     * "Connecting automatically in 12 s" with Connect now and Cancel. Clicking the countdown text pauses it;
     * clicking again resumes from the same number of seconds.
     */
    @ViewBuilder private var autoConnectNotice: some View {
        if !model.running, autoConnectAt != nil || autoConnectPaused != nil {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                HStack(spacing: 8) {
                    Button(action: toggleAutoConnectPause) {
                        if let remaining = autoConnectPaused {
                            Label("Auto-connect paused at \(Int(remaining.rounded(.up))) s — click to resume",
                                  systemImage: "play.circle")
                        } else if let due = autoConnectAt {
                            Label("Connecting automatically in \(max(0, Int(due.timeIntervalSince(context.date).rounded(.up)))) s",
                                  systemImage: "pause.circle")
                        }
                    }
                    .foregroundStyle(autoConnectPaused == nil ? Color.primary : Color.orange)
                    .help(autoConnectPaused == nil ? "Pause the countdown" : "Resume the countdown")
                    Button("Connect now") {
                        cancelAutoConnect()

                        connect()
                    }
                    Button("Cancel") { cancelAutoConnect() }
                }
                .font(.caption)
                .buttonStyle(.borderless)
            }
        }
    }

    private func toggleAutoConnectPause() {
        if let remaining = autoConnectPaused {
            autoConnectPaused = nil
            autoConnectAt = Date().addingTimeInterval(max(1, remaining))
        } else if let due = autoConnectAt {
            autoConnectPaused = max(1, due.timeIntervalSinceNow)
            autoConnectAt = nil
        }
    }

    /** Writes the station's callsign, server, messaging choice and fixed position as an APRSIS32-style profile. */
    private func exportStationProfile() {
        let d = UserDefaults.standard
        let fixed = BeaconSync.fixedCoordinate(d)
        let altitude = Double((d.string(forKey: "fixedAltitudeMeters") ?? "").trimmingCharacters(in: .whitespaces))
        stationProfile = StationProfileFile(data: StationProfileExport.xml(
            callsign: normalizedCallsign(callsign), host: server.trimmingCharacters(in: .whitespaces),
            port: Int(port.trimmingCharacters(in: .whitespaces)) ?? 14580, messaging: enableSending,
            coordinates: fixed.map { ($0.latitude, $0.longitude, altitude) }))
        savingStationProfile = true
    }

    private func cancelAutoConnect() {
        autoConnectAt = nil
        autoConnectPaused = nil
    }

    /** Turns GPS on or off from the map bar or the GPS switch and remembers the choice for the next launch. */
    private func setGPS(_ on: Bool) {
        gpsOn = on
        if on { gps.start() } else { gps.stop() }
    }

    /**
     * GPS left on with the GPS switch, or needed for beaconing from GPS: both survive restarts, so start GPS at
     * launch and on returning to the foreground (going to the background stops it without changing the choice).
     */
    private func startBeaconGPSIfNeeded() {
        let defaults = UserDefaults.standard
        let source = BeaconSource(rawValue: defaults.string(forKey: "beaconSource") ?? "") ?? .gps
        let beaconing = defaults.bool(forKey: "beaconEnabled") && source == .gps
        if !gps.tracking, StationStartup.shouldResumeGPS(manualGPS: gpsOn, gpsBeaconing: beaconing, touring: Tour.enabled) { gps.start() }
    }

    private func applyPortableSettings(_ imported: PortableSettings.Import) {
        guard !model.running else { return }
        cancelAutoConnect()
        imported.apply(to: .standard)
        passcode = imported.passcode ?? ""
        refreshSavedPasscode()
        if imported.values["mapLatitude"] != nil || imported.values["mapLongitude"] != nil {
            let location = Self.savedCenter()
            followGPS = false
            center = location
            focus = MapFocus(callsign: "", coordinate: location)
        }
    }

    private func saveTypedPasscode() {
        let account = normalizedCallsign(callsign)
        let typed = passcode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard AprsProtocol.shared.validCallsign(value: account), PortableSettings.validPasscode(typed) else {
            validationError = true
            return
        }
        callsign = account
        do {
            try PortableSettingsDisk.save(passcode: typed)
            passcode = ""
            refreshSavedPasscode()
        } catch {
            legacyImportStatus = "Unable to save settings.toml."
        }
    }

    private func refreshSavedPasscode() {
        hasSavedPasscode = PortableSettingsDisk.load(for: normalizedCallsign(callsign)) != nil
    }

    private func connect() {
        let account = normalizedCallsign(callsign)
        let typed = passcode.trimmingCharacters(in: .whitespacesAndNewlines)
        // The station profile stores newly entered credentials in settings.toml.
        let credential = typed.isEmpty ? (PortableSettingsDisk.load(for: account) ?? "") : typed
        guard let tcpPort = Int32(port.trimmingCharacters(in: .whitespacesAndNewlines)),
              typed.isEmpty || PortableSettings.validPasscode(typed),
              !enableSending || PortableSettings.validPasscode(credential),
              model.connect(account: account, passcode: enableSending ? credential : "-1",
                            host: server.trimmingCharacters(in: .whitespacesAndNewlines),
                            port: tcpPort, areas: coverageAreas, watch: watchCalls) else {
            validationError = true
            return
        }
        deliberatelyDisconnected = false
        callsign = account
        if !typed.isEmpty {
            do { try PortableSettingsDisk.save(passcode: typed) }
            catch { legacyImportStatus = "Unable to save settings.toml." }
        }
        refreshSavedPasscode()
        passcode = ""
    }
}

/** One receive circle: a point and its range in miles. */
#endif  // !os(tvOS): StationMap

struct CoverageArea: Equatable {
    var name: String
    var coordinate: CLLocationCoordinate2D
    var radiusMiles: Int

    static func == (a: CoverageArea, b: CoverageArea) -> Bool {
        a.name == b.name && a.radiusMiles == b.radiusMiles
            && a.coordinate.latitude == b.coordinate.latitude && a.coordinate.longitude == b.coordinate.longitude
    }
}

enum RangeSetting {
    /** APRS-IS range filters are limited here to 1–1000 miles (about 1609 km). */
    static func clamp(_ miles: Int) -> Int { min(1000, max(1, miles)) }
}

#if !os(tvOS)
/** A compact miles field for the Map page. Out-of-range entries snap to 1–1000 when you finish editing. */
private struct RangeField: View {
    let label: String
    @Binding var value: Int

    var body: some View {
        HStack(spacing: 4) {
            Text(label).font(.caption)
            TextField(label, value: $value, format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: 64)
                .multilineTextAlignment(.trailing)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .onSubmit { value = RangeSetting.clamp(value) }
                .accessibilityLabel("\(label) range in miles")
        }
    }
}

/**
 The credits in the map's lower right corner. "© OpenStreetMap contributors" is always shown (OpenStreetMap's
 licence asks for it whenever the map is on screen); the dedication joins it for the first 5 seconds after
 launch and then for 5 seconds every 5 minutes.
 */
private struct MapCredits: View {
    let custom: Bool
    @AppStorage("customTileAttribution") private var attribution = "Map tiles"
    @AppStorage("customTileAttributionURL") private var creditsURL = ""
    static let dedication = "Brought to you by KJ4DXK\nand\nProgrammed by KC9KKO\nIn memory of\nLynn KJ4ERJ"
    /** Set the first time the map is drawn, which is right after launch. */
    private static let launched = Date()

    static func showsDedication(at date: Date) -> Bool {
        let elapsed = date.timeIntervalSince(launched)
        return elapsed.truncatingRemainder(dividingBy: 300) < 5
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let dedicate = Self.showsDedication(at: context.date)
            VStack(alignment: .trailing, spacing: 3) {
                if dedicate {
                    Text(Self.dedication)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                }
                if custom {
                    if let url = URL(string: creditsURL), ["http", "https"].contains(url.scheme ?? "") {
                        Link(attribution, destination: url)
                    } else {
                        Text(attribution)
                    }
                } else {
                    Link("© OpenStreetMap contributors", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                }
            }
            .font(.caption2)
            .padding(5)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 4))
            .padding(6)
            .animation(.easeInOut(duration: 0.6), value: dedicate)
        }
    }
}

#endif

/** The app's tabs in the order shown; the tags are the values `tab` takes. */
struct AppTab: Identifiable {
    let tag: Int
    let title: String
    let icon: String
    var id: Int { tag }

    static let all = [
        AppTab(tag: 0, title: "Map", icon: "map"),
        AppTab(tag: 2, title: "Stations", icon: "list.bullet"),
        AppTab(tag: 1, title: "Messages", icon: "bubble.left.and.bubble.right"),
        AppTab(tag: 4, title: "Bulletins", icon: "megaphone"),
        AppTab(tag: 6, title: "Settings", icon: "person.crop.circle"),
        AppTab(tag: 3, title: "Setup", icon: "gearshape"),
        AppTab(tag: 5, title: "Tools", icon: "wrench.and.screwdriver"),
    ]
}

#if os(iOS)
/**
 * The iPhone and iPad tab bar: every tab gets an equal share of the width; when the screen is too narrow for
 * all of them at a readable size, the bar scrolls sideways and keeps the selected tab in view.
 */
struct AppTabBar: View {
    @Binding var selection: Int
    let badge: (Int) -> Int
    private let minimumWidth: CGFloat = 54

    var body: some View {
        GeometryReader { geometry in
            let count = CGFloat(AppTab.all.count)
            let fits = geometry.size.width >= count * minimumWidth
            let width = fits ? geometry.size.width / count : 64
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(AppTab.all) { item in
                            button(item).frame(width: width).id(item.tag)
                        }
                    }
                    .frame(height: geometry.size.height)
                }
                .scrollDisabled(fits)
                .onChange(of: selection, initial: true) { _, selected in
                    if !fits { withAnimation { reader.scrollTo(selected, anchor: .center) } }
                }
            }
        }
        .frame(height: 50)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private func button(_ item: AppTab) -> some View {
        let selected = selection == item.tag
        let count = badge(item.tag)
        return Button { selection = item.tag } label: {
            VStack(spacing: 3) {
                Image(systemName: item.icon)
                    .font(.system(size: 19))
                    .frame(height: 24)
                    .overlay(alignment: .topTrailing) {
                        if count > 0 {
                            Text(count > 99 ? "99+" : "\(count)")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(.red))
                                .fixedSize()
                                .offset(x: 12, y: -4)
                        }
                    }
                Text(item.title)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(selected ? Color.accentColor : Color.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .accessibilityValue(count > 0 ? "\(count)" : "")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}
#endif
