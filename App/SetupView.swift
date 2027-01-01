#if !os(tvOS)  // Not part of the Apple TV app (TVApp.swift has its own screens).
import AprsCore
import CoreLocation
import SwiftUI

/** Setup tab: beacon, radio, map layers, offline maps, callsign lookup, display and alerts. */
struct SetupView: View {
    let core: AppleAprs
    let mapCenter: CLLocationCoordinate2D
    @ObservedObject var gps: GPSTracker
    @Binding var releasePage: ReleasePage?
    let disconnected: Bool
    let onPortableImport: (PortableSettings.Import) -> Void
    @State private var search = ""

    private let sections = [
        ("beacon", "Beacon", "GPS SmartBeaconing location position interval"),
        ("status", "Status and telemetry", "reports interval"),
        ("ports", "Radio ports", "TNC RF KISS serial Bluetooth TCP modem IGate digipeater"),
        ("cat", "CAT virtual radio", "rig control channels"),
        ("weather", "Weather station", "Tempest wxnow weather feed"),
        ("services", "Services", "network APRS-IS CWOP archive"),
        ("layers", "Map layers", "labels circles radar paths trails"),
        ("reference", "Reference layers", "roads counties boundaries"),
        ("offline", "Offline maps", "download cache tiles"),
        ("tracklog", "Track logs", "CSV GPX retention"),
        ("watchalerts", "Watched-station alerts", "proximity sound"),
        ("fcc", "FCC callsign database", "lookup"),
        ("portable", "Portable settings", "TOML import export APRSERJ64 transfer"),
        ("display", "Display, alerts and updates", "units notifications version about releases")
    ]
    @AppStorage("useMetric") private var metric = false
    @AppStorage("tilePreset") private var tilePreset: TilePreset = .project
    @AppStorage("customTileURL") private var customTileURL = ""
    @AppStorage("customTileAttribution") private var customTileAttribution = "Map tiles"
    @AppStorage("customTileAttributionURL") private var customTileAttributionURL = ""
    @AppStorage("mapOnlineEnabled") private var mapOnlineEnabled = true
    @AppStorage("offlineTilesOnly") private var offlineTilesOnly = false
    @AppStorage("notifyMessages") private var notify = true
    @AppStorage("layerTracks") private var tracks = true
    @AppStorage("layerCoverage") private var coverage = false
    @AppStorage("layerDeadReckoning") private var deadReckoning = true
    @AppStorage("layerRings") private var rings = false
    @AppStorage("ringSpacingMiles") private var ringSpacing = 10.0
    @AppStorage("ringCount") private var ringCount = 4
    @AppStorage("nwsEnabled") private var nws = true
    @AppStorage("layerLabels") private var labels: StationLabels = .callsign
    @AppStorage("layerDF") private var df = true
    @AppStorage("layerHorizons") private var horizons = false
    @AppStorage("layerAmbiguity") private var ambiguity = true
    @AppStorage("layerShapes") private var shapes = true
    @AppStorage("radarOpacity") private var radar = 0.0
    @AppStorage("layerPathsRF") private var pathsRF = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
          ScrollViewReader { proxy in
            Form {
                Section {
                    TextField("Find a setting", text: $search)
                    if !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        let results = sections.filter {
                            ($0.1 + " " + $0.2).localizedCaseInsensitiveContains(search.trimmingCharacters(in: .whitespacesAndNewlines))
                        }
                        if results.isEmpty { Text("No matching sections").foregroundStyle(.secondary) }
                        ForEach(results, id: \.0) { section in
                            Button(section.1) {
                                search = ""
                                withAnimation { proxy.scrollTo(section.0, anchor: .top) }
                            }
                        }
                    }
                }
                BeaconSections(core: core, mapCenter: mapCenter, now: context.date, gps: gps).id("beacon")
                StatusTelemetrySections(core: core).id("status")
                PortsSection(core: core).id("ports")
                #if os(macOS)
                GpsSourceSection(core: core).id("gps")
                #endif
                CatRigSection().id("cat")
                WeatherStationSections(core: core).id("weather")
                ServicesSections(core: core).id("services")
                Section {
                    Picker("Base map", selection: $tilePreset) {
                        ForEach(TilePreset.allCases) { Text($0.rawValue).tag($0) }
                    }
                    if tilePreset == .custom {
                        TextField("Tile URL with {z}, {x} and {y}", text: $customTileURL)
                        if !PortableSettings.validTileTemplate(customTileURL) {
                            Text("Enter a valid XYZ tile URL").font(.caption).foregroundStyle(Color.orange)
                        }
                        TextField("Map attribution", text: $customTileAttribution)
                        TextField("Attribution link", text: $customTileAttributionURL)
                    }
                    Toggle("Fetch base tiles", isOn: $mapOnlineEnabled)
                    Toggle("Use cached base tiles only", isOn: $offlineTilesOnly)
                    Toggle("Paths of travel", isOn: $tracks)
                    Toggle("Dead reckoning for moving stations", isOn: $deadReckoning)
                    Toggle("PHG coverage circles", isOn: $coverage)
                    Toggle("NWS warning areas", isOn: $nws)
                    Picker("Station labels", selection: $labels) {
                        ForEach(StationLabels.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Toggle("Packet paths for stations heard on RF", isOn: $pathsRF)
                    Toggle("Direction finding beams", isOn: $df)
                    Toggle("Radio horizon for aircraft and balloons", isOn: $horizons)
                    Toggle("Ambiguous positions as shaded areas", isOn: $ambiguity)
                    Toggle("Lines and areas from multiline objects", isOn: $shapes)
                    HStack {
                        Text("Weather radar")
                        Slider(value: $radar, in: 0...0.9, step: 0.1)
                        Text(radar == 0 ? "Off" : "\(Int(radar * 100))%").monospacedDigit().frame(width: 44)
                    }
                    Toggle("Range rings", isOn: $rings)
                    if rings {
                        Picker("Ring spacing", selection: $ringSpacing) {
                            ForEach([1.0, 2.0, 5.0, 10.0, 25.0, 50.0, 100.0], id: \.self) {
                                Text(Units.distance($0 * 1609.344, metric: metric)).tag($0)
                            }
                        }
                        Stepper("\(ringCount) rings", value: $ringCount, in: 1...10)
                    }
                } header: {
                    Text("Map layers")
                } footer: {
                    Text("Dead reckoning draws a dashed line to where a moving station should be now, from its last course and speed (up to 10 minutes). Range rings are centered on your GPS fix, or the map center when GPS is off. Weather radar is the NEXRAD composite from Iowa Environmental Mesonet (USA).")
                }
                .id("layers")
                ReferenceLayersSection().id("reference")
                OfflineMapsSection().id("offline")
                TrackLogSection().id("tracklog")
                WatchAlertSection().id("watchalerts")
                FCCDatabaseSection().id("fcc")
                PortableSettingsSection(disconnected: disconnected, onImport: onPortableImport).id("portable")
                Section {
                    Button("Check for updates") { releasePage = .updates }
                    Button("About APRSERJi") { releasePage = .about }
                    Toggle("Metric units", isOn: $metric)
                    Toggle("Notify me of new messages", isOn: $notify)
                        .onChange(of: notify) { _, on in if on { MessageNotifier.shared.requestAuthorization() } }
                    #if os(macOS)
                    Button("Reset window size") { MainWindow.resetSize() }
                        .help("Return the window to its normal size, centered — or press ⌥⌘0 (Window ▸ Reset Window Size) anytime.")
                    #endif
                } header: {
                    Text("Display & alerts")
                } footer: {
                    // The app's name, version and build, at the very bottom of Setup.
                    Text(AppInfo.versionLine)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 12)
                }
                .id("display")
            }
            .formStyle(.grouped)
            // The screenshot tour scrolls to each part of Setup in turn.
            .onReceive(TourDirector.shared.$scene) { scene in
                if let anchor = scene?.setup { proxy.scrollTo(anchor, anchor: .top) }
            }
          }
        }
    }
}
#endif
