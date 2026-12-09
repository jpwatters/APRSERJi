import AprsCore
#if os(macOS)
import AppKit
#endif
import Charts
import CoreLocation
import SwiftUI
import UniformTypeIdentifiers

/** The Tools tab's pages, so a page can also be opened from code (the screenshot tour). */
enum ToolPage: String, CaseIterable, Hashable {
    case objects, beaconJournal = "beacon-journal", packetMonitor = "packet-monitor", email
    case frequencies, platforms, dx, history
    case satellites, directionFinding = "direction-finding", digitalLogs = "digital-logs", importedLayers = "imported-layers"

    var title: String {
        switch self {
        case .objects: return "Objects, items & bulletins"
        case .beaconJournal: return "Beacon journal"
        case .packetMonitor: return "Packet monitor"
        case .email: return "Send email or iMessage"
        case .frequencies: return "Frequencies"
        case .platforms: return "Platforms (radios & software)"
        case .dx: return "RF DX"
        case .history: return "Station history & telemetry graphs"
        case .satellites: return "Satellites"
        case .directionFinding: return "Direction finding"
        case .digitalLogs: return "Digital-mode logs (FT8, JS8Call, JT65)"
        case .importedLayers: return "Imported GPX & OSM layers"
        }
    }

    var icon: String {
        switch self {
        case .objects: return "flag"
        case .beaconJournal: return "list.bullet.rectangle"
        case .packetMonitor: return "waveform.path.ecg"
        case .email: return "envelope"
        case .frequencies: return "dot.radiowaves.left.and.right"
        case .platforms: return "cpu"
        case .dx: return "scope"
        case .history: return "chart.xyaxis.line"
        case .satellites: return "globe.americas"
        case .directionFinding: return "location.north.line"
        case .digitalLogs: return "waveform"
        case .importedLayers: return "square.3.layers.3d.down.right"
        }
    }
}

/** The Tools tab: monitors, lists and utilities. */
struct ToolsView: View {
    let core: AppleAprs
    let stations: [StationDetail]
    let origin: CLLocationCoordinate2D
    let originLabel: String
    let mapCenter: CLLocationCoordinate2D
    let myPosition: CLLocationCoordinate2D?
    let telemetry: [String: TelemetryReport]
    let onShowOnMap: (CLLocationCoordinate2D, String?) -> Void
    let onMessage: (String) -> Void
    let onMultiTrack: () -> Void
    @Binding var path: [ToolPage]

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section("Your station") {
                    link(.objects); link(.beaconJournal); link(.packetMonitor); link(.email)
                }
                Section("Stations") {
                    link(.frequencies); link(.platforms); link(.dx); link(.history)
                    Button { onMultiTrack() } label: { Label("MultiTrack (follow up to 8 stations)", systemImage: "rectangle.split.2x2") }
                }
                Section("Map") {
                    link(.satellites); link(.directionFinding); link(.digitalLogs); link(.importedLayers)
                }
            }
            .navigationTitle("Tools")
            .navigationDestination(for: ToolPage.self) { page($0) }
            #if os(iOS)
            // On iPhone, Tools sits under the More tab, whose own bar would add a second back button.
            .background(HideMoreNavigationBar())
            #endif
        }
        #if os(iOS)
        .onDisappear { HideMoreNavigationBar.restore() }
        #endif
    }

    private func link(_ page: ToolPage) -> some View {
        NavigationLink(value: page) { Label(page.title, systemImage: page.icon) }
    }

    @ViewBuilder private func page(_ page: ToolPage) -> some View {
        switch page {
        case .objects: ObjectsView(core: core, mapCenter: mapCenter, myPosition: myPosition)
        case .beaconJournal: BeaconJournalView(core: core)
        case .packetMonitor: PacketMonitorView(core: core)
        case .email: EmailView(core: core)
        case .frequencies: FrequencyView(stations: stations, origin: origin, onShowOnMap: onShowOnMap)
        case .platforms: PlatformsView(core: core, stations: stations, onShowOnMap: onShowOnMap)
        case .dx: DxView(core: core, onShowOnMap: onShowOnMap)
        case .history: HistoryView(core: core, telemetry: telemetry, onShowOnMap: onShowOnMap)
        case .satellites: SatellitesView(core: core, observer: origin)
        case .directionFinding: DirectionFindingView(origin: origin, originLabel: originLabel)
        case .digitalLogs: DigitalLogsView(onShowOnMap: onShowOnMap)
        case .importedLayers: ImportedLayersView()
        }
    }
}

#if os(iOS)
/**
 Hides the navigation bar of the tab bar's More list while Tools is shown inside it: Tools has its own
 navigation, and two bars would give each Tools page two back buttons. The More bar comes back when Tools
 goes away (tap More again to return to the list). On iPad, where there is no More list, it does nothing.
 */
private struct HideMoreNavigationBar: UIViewControllerRepresentable {
    private static weak var hidden: UINavigationController?

    static func restore() {
        hidden?.setNavigationBarHidden(false, animated: false)
        hidden = nil
    }

    final class Probe: UIViewController {
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            // This view sits in Tools' own navigation; the one around that is the More list's.
            guard let outer = navigationController?.navigationController else { return }
            outer.setNavigationBarHidden(true, animated: false)
            HideMoreNavigationBar.hidden = outer
        }
    }

    func makeUIViewController(context: Context) -> Probe { Probe() }
    func updateUIViewController(_ controller: Probe, context: Context) {}
}
#endif

struct PacketMonitorView: View {
    let core: AppleAprs
    @State private var paused = false
    @State private var shown: [PacketLogEntry] = []
    @State private var search = ""
    @State private var port = "All"
    @State private var direction = "Both"
    @State private var exportText: String?

    private var ports: [String] { ["All"] + Array(Set(core.packetLogEntries.map(\.port))).sorted() }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Picker("Port", selection: $port) { ForEach(ports, id: \.self) { Text($0).tag($0) } }.fixedSize()
                Picker("Direction", selection: $direction) {
                    Text("RX + TX").tag("Both"); Text("RX").tag("RX"); Text("TX").tag("TX")
                }
                .pickerStyle(.segmented).fixedSize()
                Toggle(paused ? "Paused" : "Live", isOn: $paused).toggleStyle(.button)
                Spacer()
                ShareLink(item: shown.map { "\(Self.time($0.timeMillis)) \($0.port) \($0.direction) \($0.line)" }.joined(separator: "\n")) {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
            }
            .padding(.horizontal)
            List(shown.reversed(), id: \.sequence) { entry in
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(Self.time(entry.timeMillis)) · \(entry.port) · \(entry.direction)")
                        .font(.caption2).foregroundStyle(entry.direction == "TX" ? Color.orange : Color.secondary)
                    Text(entry.line).font(.caption.monospaced()).textSelection(.enabled)
                }
            }
        }
        .navigationTitle("Packet monitor")
        .alwaysSearchable(text: $search, prompt: "Callsign or text (* ? wildcards)")
        .task {
            while !Task.isCancelled {
                if !paused { refresh() }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func refresh() {
        let query = SearchPattern(search)
        shown = core.packetLogEntries.filter { e in
            (port == "All" || e.port == port) && (direction == "Both" || e.direction == direction) &&
                query.matches(e.line)
        }.suffix(1000)
    }

    static func time(_ millis: Int64) -> String {
        Date(timeIntervalSince1970: Double(millis) / 1000).formatted(date: .omitted, time: .standard)
    }
}

struct BeaconJournalView: View {
    let core: AppleAprs
    var body: some View {
        TimelineView(.periodic(from: .now, by: 2)) { _ in
            List(core.beaconJournal.reversed(), id: \.self) { entry in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(entry.kind).font(.headline)
                        Text(entry.reason).font(.caption).padding(.horizontal, 5).background(.quaternary, in: Capsule())
                        Spacer()
                        Text(PacketMonitorView.time(entry.timeMillis)).font(.caption).foregroundStyle(.secondary)
                    }
                    Text("via \(entry.routes)").font(.caption).foregroundStyle(.secondary)
                    Text(entry.packet).font(.caption.monospaced()).textSelection(.enabled)
                }
            }
            .overlay { if core.beaconJournal.isEmpty { ContentUnavailableView("Nothing sent yet", systemImage: "antenna.radiowaves.left.and.right") } }
        }
        .navigationTitle("Beacon journal")
    }
}

/** How Send email sends: over APRS through an email gateway, or with this device's Messages or Mail app. */
enum SendRoute: String, CaseIterable, Identifiable {
    case aprs, messages, mail
    var id: String { rawValue }
    var title: String {
        switch self {
        case .aprs: return "APRS email (gateway)"
        case .messages: return "Messages (iMessage)"
        case .mail: return "Mail"
        }
    }
}

struct EmailView: View {
    let core: AppleAprs
    @AppStorage("callsign") private var callsign = ""
    @AppStorage("emailGateway") private var gateway = "EMAIL-2"
    @AppStorage("emailRoute") private var routeRaw = SendRoute.aprs.rawValue
    @State private var address = ""
    @State private var bodyText = ""
    @State private var result: String?
    @AppStorage(RecentAddresses.key) private var recentStore = ""
    @AppStorage(QRZAccount.userKey) private var qrzUser = ""
    @State private var qrzPassword = ""
    @State private var qrzSaved = QRZAccount.isConfigured
    @State private var qrzStatus: String?
    @State private var qrzBusy = false
    /** Set when the Keychain's and settings.toml's QRZ.com logins differ: the two user names, to ask which to use. */
    @State private var qrzConflict: (keychain: String, toml: String)?
    @State private var qrzPendingLookup: String?
    /** The address last filled in from a suggestion, so the suggestions hide until the text changes again. */
    @State private var picked = ""
    @ObservedObject private var contacts = ContactDirectory.shared
    @Environment(\.openURL) private var openURL

    private var route: SendRoute { SendRoute(rawValue: routeRaw) ?? .aprs }

    var body: some View {
        Form {
            Picker("Send by", selection: $routeRaw) {
                ForEach(SendRoute.allCases) { Text($0.title).tag($0.rawValue) }
            }
            .pickerStyle(.menu)
            .onChange(of: routeRaw) { _, _ in result = nil }
            HStack {
                TextField(route == .messages ? "To (phone number or Apple Account email)" : "To (email address)", text: $address)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(route == .messages ? .default : .emailAddress)
                    #endif
                let recent = RecentAddresses.list(recentStore).filter { route == .messages || $0.contains("@") }
                if !recent.isEmpty {
                    Menu {
                        ForEach(recent, id: \.self) { item in Button(item) { address = item } }
                        Divider()
                        Button("Clear recent addresses", role: .destructive) { recentStore = "" }
                    } label: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Recent addresses")
                }
                ContactPickerButton(field: route == .messages ? .phoneOrEmail : .email) { choose($0) }
            }
            suggestions
            TextField("Message", text: $bodyText, axis: .vertical).lineLimit(3...8)
            if route == .aprs {
                Text("\(bodyText.count)/300").font(.caption).foregroundStyle(.secondary)
                TextField("Gateway", text: $gateway)
            }
            Button(route == .aprs ? "Send" : "Open in \(route == .messages ? "Messages" : "Mail")") { send() }
                // Messages and Mail open even with nothing filled in: the recipient and text can be chosen there.
                .disabled(route == .aprs && (address.trimmingCharacters(in: .whitespaces).isEmpty
                                             || bodyText.isEmpty || callsign.isEmpty))
            if let result { Text(result).font(.caption) }
            Section {
                switch route {
                case .aprs:
                    Text("Sent over APRS, so it works by radio without internet. Long messages are split into numbered parts, each carrying the address. EMAIL-2 replies come back as messages; they need a verified login or a radio port.")
                case .messages:
                    Text("Opens Messages with the text filled in; Messages sends it as an iMessage, or as a text if the recipient doesn't use iMessage. Needs internet or cell service, not APRS.")
                case .mail:
                    Text("Opens Mail with the text filled in, to send from your own email account. Needs internet, not APRS.")
                }
            }
            .font(.caption).foregroundStyle(.secondary)
            qrzLogin
        }
        .formStyle(.grouped)
        .navigationTitle("Send email or iMessage")
        .task {
            checkQRZConflict()
            await contacts.prepare()
        }
        .alert("Which QRZ.com login?", isPresented: Binding(get: { qrzConflict != nil },
                                                           set: { if !$0 { qrzConflict = nil } })) {
            Button("Keychain (\(qrzConflict?.keychain ?? ""))") {
                QRZAccount.keepKeychain()
                resolvedQRZConflict()
            }
            Button("settings.toml (\(qrzConflict?.toml ?? ""))") {
                QRZAccount.useTOML()
                resolvedQRZConflict()
            }
            Button("Cancel", role: .cancel) { qrzPendingLookup = nil }
        } message: {
            Text("The QRZ.com login saved in the Keychain differs from the one in settings.toml. Choosing settings.toml copies it into the Keychain; keeping the Keychain's isn't asked again unless settings.toml changes.")
        }
    }

    /** Asks which login to use when the Keychain's and settings.toml's differ. Returns true when it asked. */
    @discardableResult
    private func checkQRZConflict() -> Bool {
        guard let conflict = QRZAccount.conflict else { return false }
        qrzConflict = (conflict.keychain.username, conflict.toml.username)
        return true
    }

    private func resolvedQRZConflict() {
        qrzConflict = nil
        qrzSaved = QRZAccount.isConfigured
        qrzUser = QRZAccount.username
        if let call = qrzPendingLookup {
            qrzPendingLookup = nil
            lookUpOnQRZ(call)
        }
    }

    private var qrzSource: String {
        if QRZAccount.keychainLogin != nil { return " (saved)" }
        if QRZAccount.tomlLogin != nil { return " (from settings.toml)" }
        return ""
    }

    /** The callsign typed in To (without its SSID), when it looks like one and isn't an address. */
    private var typedCallsign: String? {
        let text = address.trimmingCharacters(in: .whitespaces).uppercased()
        guard !text.contains("@"), text.range(of: #"^[A-Z0-9]{1,3}[0-9][A-Z]{1,4}(-[0-9]{1,2})?$"#,
                                                options: .regularExpression) != nil else { return nil }
        return String(text.split(separator: "-").first ?? "")
    }

    /** People from Contacts matching what's typed in To, and a QRZ.com lookup when it's a callsign. */
    @ViewBuilder private var suggestions: some View {
        let typed = address.trimmingCharacters(in: .whitespaces)
        if !typed.isEmpty, typed != picked {
            ForEach(contacts.matches(typed, emailOnly: route != .messages)) { entry in
                Button { choose(entry.value) } label: {
                    HStack {
                        Image(systemName: entry.isEmail ? "envelope" : "phone").foregroundStyle(.secondary)
                        Text(entry.name.isEmpty ? entry.value : entry.name)
                        Spacer()
                        if !entry.name.isEmpty { Text(entry.value).foregroundStyle(.secondary) }
                    }
                    .font(.callout)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if let call = typedCallsign {
                Button { lookUpOnQRZ(call) } label: {
                    HStack {
                        Image(systemName: "magnifyingglass")
                        Text(qrzSaved ? "Look up \(call)'s email on QRZ.com" : "Log in to QRZ.com below to look up \(call)")
                        if qrzBusy { Spacer(); ProgressView().controlSize(.small) }
                    }
                    .font(.callout)
                }
                .buttonStyle(.borderless)
                .disabled(!qrzSaved || qrzBusy)
            }
        }
        if !contacts.canRead && contacts.access != .notDetermined {
            Text("Contacts access is off, so typing doesn't suggest people; the Contacts button still works. Turn it on in System Settings or Settings › Privacy & Security › Contacts.")
                .font(.caption).foregroundStyle(.secondary)
        }
        if let qrzStatus { Text(qrzStatus).font(.caption).foregroundStyle(.secondary) }
    }

    /** The QRZ.com login, kept in the Keychain, used to look up a callsign's email address. */
    private var qrzLogin: some View {
        Section {
            DisclosureGroup("QRZ.com login" + (qrzSaved ? qrzSource : "")) {
                if QRZAccount.keychainLogin == nil, let toml = QRZAccount.tomlLogin {
                    Text("Using the login in settings.toml ([qrz] username \(toml.username)). Save one here to keep it in the Keychain instead.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                TextField("QRZ.com user name", text: $qrzUser)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                SecureField(QRZAccount.keychainLogin != nil ? "Password (saved; type to replace)" : "Password", text: $qrzPassword)
                HStack {
                    Button("Save") {
                        if QRZAccount.save(username: qrzUser, password: qrzPassword) {
                            qrzPassword = ""
                            qrzSaved = true
                            qrzStatus = "QRZ.com login saved."
                        } else {
                            qrzStatus = "Couldn't save the QRZ.com password in the Keychain."
                        }
                    }
                    .disabled(qrzUser.trimmingCharacters(in: .whitespaces).isEmpty || qrzPassword.isEmpty)
                    if QRZAccount.keychainLogin != nil {
                        Button("Forget", role: .destructive) {
                            QRZAccount.forget()
                            qrzSaved = QRZAccount.isConfigured
                            qrzStatus = qrzSaved ? "Keychain login removed; the login in settings.toml is used now."
                                                 : "QRZ.com login removed."
                        }
                    }
                }
                Text("Type a callsign in To to look up the email address the ham lists on QRZ.com. Email addresses come only with a QRZ XML Logbook Data subscription. The password stays in the Keychain on this device; a [qrz] username and password in settings.toml are used when the Keychain has none.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func choose(_ value: String) {
        address = value
        picked = value
        qrzStatus = nil
    }

    private func lookUpOnQRZ(_ call: String) {
        if checkQRZConflict() {
            qrzPendingLookup = call
            return
        }
        qrzBusy = true
        qrzStatus = nil
        Task {
            do {
                let entry = try await QRZClient.shared.lookup(call)
                if let email = entry.email {
                    choose(email)
                    qrzStatus = "\(entry.callsign)\(entry.name.isEmpty ? "" : " (\(entry.name))") on QRZ.com: \(email)"
                } else {
                    qrzStatus = "QRZ.com has no email address for \(entry.callsign)\(entry.name.isEmpty ? "" : " (\(entry.name))"). It needs a QRZ XML subscription, and the ham must list one."
                }
            } catch {
                qrzStatus = error.localizedDescription
            }
            qrzBusy = false
        }
    }

    private func send() {
        let to = address.trimmingCharacters(in: .whitespaces)
        recentStore = RecentAddresses.adding(to, to: recentStore)
        switch route {
        case .aprs:
            Task {
                let ok = (try? await core.email(account: normalizedCallsign(callsign), gateway: gateway, address: to, body: bodyText))?.boolValue ?? false
                result = ok ? "Queued in Messages (to \(gateway))." : "Check the address and text (up to 300 printable characters, no { | ~)."
                if ok { bodyText = "" }
            }
        case .messages:
            #if os(macOS)
            if let service = NSSharingService(named: .composeMessage), service.canPerform(withItems: [bodyText]) {
                if !to.isEmpty { service.recipients = [to] }
                service.perform(withItems: [bodyText])
                result = "Opened in Messages; press Return there to send."
            } else {
                result = "Messages isn't available on this Mac."
            }
            #else
            open(URL(string: "sms:\(Self.escape(to))&body=\(Self.escape(bodyText))"), app: "Messages")
            #endif
        case .mail:
            let subject = callsign.isEmpty ? "APRSERJi" : "From \(normalizedCallsign(callsign))"
            open(URL(string: "mailto:\(Self.escape(to, keeping: "@"))?subject=\(Self.escape(subject))&body=\(Self.escape(bodyText))"),
                 app: "Mail")
        }
    }

    private func open(_ url: URL?, app: String) {
        guard let url else { result = "Check the address."; return }
        openURL(url) { accepted in
            result = accepted ? "Opened in \(app); send it from there." : "\(app) isn't available on this device."
        }
    }

    /** Percent-encodes everything but letters, digits and -._~ (and [keeping]), so &, ?, + and = stay literal. */
    private static func escape(_ text: String, keeping extra: String = "") -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~" + extra)
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }
}

struct FrequencyView: View {
    let stations: [StationDetail]
    let origin: CLLocationCoordinate2D
    let onShowOnMap: (CLLocationCoordinate2D, String?) -> Void
    @AppStorage("useMetric") private var metric = false

    var body: some View {
        let advertised = stations.filter { $0.frequencyText != nil }
            .sorted { Geo.distance(origin, $0.coordinate) < Geo.distance(origin, $1.coordinate) }
        let malformed = stations.filter(\.frequencyMalformed)
        List {
            Section("Advertised frequencies (\(advertised.count))") {
                ForEach(advertised, id: \.callsign) { s in
                    Button { onShowOnMap(s.coordinate, s.callsign) } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(s.frequencyText ?? "").font(.headline.monospaced())
                                Text("\(s.callsign) · \(Units.distance(Geo.distance(origin, s.coordinate), metric: metric)) \(Units.compass(Geo.bearing(from: origin, to: s.coordinate)))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            if !malformed.isEmpty {
                Section("Mentions MHz but not in the standard form") {
                    ForEach(malformed, id: \.callsign) { s in
                        VStack(alignment: .leading) {
                            Text(s.callsign).font(.headline.monospaced())
                            Text(s.comment).font(.caption)
                        }
                    }
                }
            }
        }
        .navigationTitle("Frequencies")
    }
}

/**
 Stations grouped by the radio or software that sent them. Besides the stations heard since launch, it lists
 those in the station archive from the last day, so the list survives a restart; the search field stays in view.
 */
struct PlatformsView: View {
    let core: AppleAprs
    let stations: [StationDetail]
    let onShowOnMap: (CLLocationCoordinate2D, String?) -> Void
    @State private var search = ""
    @State private var archived: [StationDetail] = []

    /** Live stations first; archived ones only for callsigns not heard since launch. */
    private var all: [StationDetail] {
        let live = Set(stations.map(\.callsign))
        return stations + archived.filter { !live.contains($0.callsign) }
    }

    var body: some View {
        let query = SearchPattern(search)
        let groups = Dictionary(grouping: all.filter { query.matches($0.platform ?? "") || query.matches($0.callsign) }) { $0.platform ?? "Unknown (\($0.destination))" }
        List {
            ForEach(groups.keys.sorted { (groups[$0]?.count ?? 0) > (groups[$1]?.count ?? 0) }, id: \.self) { platform in
                DisclosureGroup("\(platform) — \(groups[platform]?.count ?? 0)") {
                    ForEach((groups[platform] ?? []).sorted { $0.callsign < $1.callsign }, id: \.callsign) { s in
                        Button("\(s.callsign)  \(s.destination)") { onShowOnMap(s.coordinate, s.callsign) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .overlay {
            if all.isEmpty {
                ContentUnavailableView("No stations yet", systemImage: "cpu",
                                       description: Text("Stations heard in the last day are listed by the radio or software that sent them."))
            } else if groups.isEmpty {
                ContentUnavailableView.search(text: search)
            }
        }
        .alwaysSearchable(text: $search, prompt: "Platform or callsign (* ? wildcards)")
        .navigationTitle("Platforms")
        .safeAreaInset(edge: .bottom) {
            Text("Device identification © aprs.fi / OH7LZB, CC BY-SA 2.0 (github.com/aprsorg/aprs-deviceid)")
                .font(.caption2).foregroundStyle(.secondary).padding(4)
        }
        .task { archived = (try? await core.recentArchivedStations(minutes: 1440)) ?? [] }
    }
}

struct DxView: View {
    let core: AppleAprs
    let onShowOnMap: (CLLocationCoordinate2D, String?) -> Void
    @State private var entries: [DxEntry] = []
    @AppStorage("useMetric") private var metric = false

    var body: some View {
        List(entries, id: \.callsign) { e in
            Button { onShowOnMap(CLLocationCoordinate2D(latitude: e.latitude, longitude: e.longitude), e.callsign) } label: {
                HStack {
                    Text(e.callsign).font(.headline.monospaced())
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text("\(Units.distance(e.distanceMeters, metric: metric)) \(Units.compass(e.bearing))")
                        Text("\(e.port) · \(Date(timeIntervalSince1970: Double(e.timeMillis) / 1000).formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.plain)
        }
        .overlay { if entries.isEmpty { ContentUnavailableView("No direct RF stations yet", systemImage: "scope", description: Text("Stations heard on a radio port with no digipeater in the path are listed by distance from you.")) } }
        .toolbar { Button("Clear") { Task { _ = try? await core.clearDx(); entries = [] } } }
        .navigationTitle("RF DX")
        .task { entries = (try? await core.dxList(limit: 100)) ?? [] }
    }
}

/** Archived tracks with GPX export, and telemetry graphs. */
struct HistoryView: View {
    let core: AppleAprs
    let telemetry: [String: TelemetryReport]
    let onShowOnMap: (CLLocationCoordinate2D, String?) -> Void
    @State private var calls: [String] = []
    @State private var search = ""

    var body: some View {
        List(calls.filter { SearchPattern(search).matches($0) }, id: \.self) { call in
            NavigationLink(call) { HistoryDetail(core: core, callsign: call, report: telemetry[call], onShowOnMap: onShowOnMap) }
        }
        .alwaysSearchable(text: $search, prompt: "Callsign (* ? wildcards)")
        .navigationTitle("Station history")
        .task { calls = (try? await core.archivedCallsigns()) ?? [] }
    }
}

struct HistoryDetail: View {
    let core: AppleAprs
    let callsign: String
    let report: TelemetryReport?
    let onShowOnMap: (CLLocationCoordinate2D, String?) -> Void
    @State private var points: [HistoryPoint] = []
    @State private var samples: [TelemetryPoint] = []
    @State private var days = 1
    @State private var showOnMap = false

    var body: some View {
        Form {
            Picker("Period", selection: $days) {
                Text("Day").tag(1); Text("Week").tag(7); Text("Month").tag(30)
            }
            .pickerStyle(.segmented)
            Section("Track — \(points.count) positions") {
                if let last = points.last {
                    Button("Show last position on map") { onShowOnMap(CLLocationCoordinate2D(latitude: last.latitude, longitude: last.longitude), callsign) }
                    Button(showOnMap ? "Remove track from map" : "Draw track on map") { toggleLayer() }
                    ShareLink(item: GpxFile(text: core.gpx(callsign: callsign, points: points), name: callsign),
                              preview: SharePreview("\(callsign).gpx")) { Label("Export GPX", systemImage: "square.and.arrow.up") }
                }
                if points.contains(where: { $0.altitudeMeters != nil }) {
                    Chart(points.filter { $0.altitudeMeters != nil }, id: \.timeMillis) { p in
                        LineMark(x: .value("Time", Date(timeIntervalSince1970: Double(p.timeMillis) / 1000)),
                                 y: .value("Altitude (m)", p.altitudeMeters?.doubleValue ?? 0))
                    }
                    .frame(height: 140)
                }
            }
            if !samples.isEmpty {
                ForEach(0..<5, id: \.self) { channel in
                    let values = samples.compactMap { s -> (Date, Double)? in
                        guard channel < s.analog.count, let raw = (s.analog[channel] as? NSNumber)?.doubleValue else { return nil }
                        return (Date(timeIntervalSince1970: Double(s.timeMillis) / 1000), scaled(raw, channel))
                    }
                    if !values.isEmpty {
                        Section(channelName(channel)) {
                            Chart(values, id: \.0) { v in
                                LineMark(x: .value("Time", v.0), y: .value(channelName(channel), v.1))
                                PointMark(x: .value("Time", v.0), y: .value(channelName(channel), v.1)).symbolSize(12)
                            }
                            .frame(height: 140)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(callsign)
        .task(id: days) {
            let since = Int64((Date().timeIntervalSince1970 - Double(days) * 86_400) * 1000)
            points = (try? await core.history(callsign: callsign, sinceMillis: since, limit: 5000)) ?? []
            samples = (try? await core.telemetryHistory(callsign: callsign, sinceMillis: since, limit: 5000)) ?? []
            showOnMap = MapExtras.shared.layers.contains { $0.name == "History \(callsign)" }
        }
    }

    private func channelName(_ i: Int) -> String {
        guard let report, i < report.channels.count else { return "A\(i + 1)" }
        let c = report.channels[i]
        return c.unit.isEmpty ? c.name : "\(c.name) (\(c.unit))"
    }

    /** Applies the station's EQNS (a·x² + b·x + c) when known. */
    private func scaled(_ raw: Double, _ i: Int) -> Double {
        guard let report, i < report.channels.count, let value = report.channels[i].value?.doubleValue,
              let r = report.channels[i].raw?.doubleValue, r != 0 else { return raw }
        return raw * value / r
    }

    private func toggleLayer() {
        let name = "History \(callsign)"
        if let i = MapExtras.shared.layers.firstIndex(where: { $0.name == name }) {
            MapExtras.shared.layers.remove(at: i)
            showOnMap = false
        } else {
            MapExtras.shared.layers.append(ImportedLayer(name: name, lines: [points.map { [$0.latitude, $0.longitude] }]))
            showOnMap = true
        }
    }
}

/** A GPX document for sharing and saving. */
struct GpxFile: Transferable {
    let text: String
    let name: String
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: UTType(filenameExtension: "gpx") ?? .xml) { file in Data(file.text.utf8) }
            .suggestedFileName { "\($0.name).gpx" }
    }
}

struct SatellitesView: View {
    let core: AppleAprs
    let observer: CLLocationCoordinate2D
    @ObservedObject private var extras = MapExtras.shared
    @State private var loading = false
    @State private var problem: String?
    @State private var selected: String?
    @State private var passes: [SatellitePass] = []
    @AppStorage("tleUrl") private var tleUrl = "https://celestrak.org/NORAD/elements/gp.php?GROUP=amateur&FORMAT=tle"
    @AppStorage("tleUpdated") private var tleUpdated = 0.0

    var body: some View {
        Form {
            Section {
                TextField("TLE source", text: $tleUrl)
                Button(loading ? "Downloading…" : "Download elements") { Task { await download() } }.disabled(loading)
                if tleUpdated > 0 {
                    Text("Elements from \(Date(timeIntervalSince1970: tleUpdated).formatted(date: .abbreviated, time: .shortened)); refresh them every few days.")
                        .font(.caption).foregroundStyle(tleUpdated < Date().timeIntervalSince1970 - 7 * 86_400 ? .orange : .secondary)
                }
                if let problem { Text(problem).font(.caption).foregroundStyle(.red) }
            } header: { Text("Elements") } footer: {
                Text("Satellite positions use SGP4 from these two-line elements. Tracked satellites show on the map with their footprint (green while above your horizon). The ISS APRS digipeater is on 145.825 MHz — check ARISS for its current status.")
            }
            Section("Satellites (\(core.satelliteList.count))") {
                ForEach(core.satelliteList.filter(\.nearEarth), id: \.name) { sat in
                    HStack {
                        Toggle(sat.name, isOn: Binding(get: { extras.trackedSatellites.contains(sat.name) }, set: { on in
                            extras.trackedSatellites.removeAll { $0 == sat.name }
                            if on { extras.trackedSatellites.append(sat.name) }
                        }))
                        Button("Passes") { selected = sat.name; computePasses(sat.name) }
                    }
                }
            }
            if let selected {
                Section("Next passes of \(selected)") {
                    if passes.isEmpty { Text("No passes above 5° in the next 24 hours.").foregroundStyle(.secondary) }
                    ForEach(passes, id: \.aosMillis) { p in
                        VStack(alignment: .leading) {
                            Text("\(date(p.aosMillis)) – \(time(p.losMillis))").font(.headline)
                            Text(String(format: "Max %.0f° at %@ · rises %@ sets %@", p.maxElevation, time(p.maxMillis),
                                        Units.compass(p.aosAzimuth), Units.compass(p.losAzimuth)))
                                .font(.caption)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Satellites")
        .task { await loadCached() }
    }

    private func date(_ ms: Int64) -> String { Date(timeIntervalSince1970: Double(ms) / 1000).formatted(date: .abbreviated, time: .shortened) }
    private func time(_ ms: Int64) -> String { Date(timeIntervalSince1970: Double(ms) / 1000).formatted(date: .omitted, time: .shortened) }

    private func computePasses(_ name: String) {
        passes = core.satellitePasses(name: name, latitude: observer.latitude, longitude: observer.longitude,
                                      altitudeMeters: 0, hours: 24, minimumElevation: 5, maximum: 8)
    }

    private static var cacheFile: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("APRSERJi/amateur.tle")
    }

    private func loadCached() async {
        if core.satelliteList.isEmpty, let text = try? String(contentsOf: Self.cacheFile, encoding: .utf8) {
            _ = core.loadSatellites(tle: text)
        }
    }

    private func download() async {
        guard let url = URL(string: tleUrl) else { return }
        loading = true
        defer { loading = false }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let text = String(decoding: data, as: UTF8.self)
            if core.loadSatellites(tle: text) > 0 {
                try? FileManager.default.createDirectory(at: Self.cacheFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? text.write(to: Self.cacheFile, atomically: true, encoding: .utf8)
                tleUpdated = Date().timeIntervalSince1970
                problem = nil
            } else {
                problem = "No valid elements in that file."
            }
        } catch {
            problem = error.localizedDescription
        }
    }

    /** Loads cached elements at launch so tracked satellites appear without opening this screen. */
    static func loadAtLaunch(core: AppleAprs) {
        if core.satelliteList.isEmpty, let text = try? String(contentsOf: cacheFile, encoding: .utf8) { _ = core.loadSatellites(tle: text) }
    }
}

struct DirectionFindingView: View {
    let origin: CLLocationCoordinate2D
    let originLabel: String
    @ObservedObject private var extras = MapExtras.shared
    @State private var bearing = 0.0
    @State private var label = ""
    @State private var length = 30.0

    var body: some View {
        Form {
            Section {
                TextField("Label (what you heard)", text: $label)
                HStack {
                    Text("Bearing")
                    Slider(value: $bearing, in: 0...359, step: 1)
                    Text("\(Int(bearing))° \(Units.compass(bearing))").monospacedDigit().frame(width: 80)
                }
                Picker("Line length", selection: $length) {
                    ForEach([5.0, 15.0, 30.0, 60.0, 120.0], id: \.self) { Text("\(Int($0)) km").tag($0) }
                }
                Button("Add bearing from \(originLabel)") {
                    extras.bearings.append(ManualBearing(label: label, latitude: origin.latitude, longitude: origin.longitude,
                                                         bearing: bearing, lengthKm: length))
                }
            } header: { Text("New bearing") } footer: {
                Text("Take bearings from two or three places; where the lines cross is the transmitter. DF reports from other stations (DFS/BRG/NRQ) are drawn too when Direction finding is on in Layers.")
            }
            Section("Bearings") {
                ForEach(extras.bearings) { b in
                    VStack(alignment: .leading) {
                        Text("\(Int(b.bearing))° \(Units.compass(b.bearing))" + (b.label.isEmpty ? "" : " · \(b.label)")).font(.headline)
                        Text("from \(Geo.format(CLLocationCoordinate2D(latitude: b.latitude, longitude: b.longitude))) · \(b.time.formatted(date: .omitted, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .onDelete { extras.bearings.remove(atOffsets: $0) }
                if !extras.bearings.isEmpty { Button("Clear all", role: .destructive) { extras.bearings = [] } }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Direction finding")
    }
}

struct DigitalLogsView: View {
    let onShowOnMap: (CLLocationCoordinate2D, String?) -> Void
    @ObservedObject private var extras = MapExtras.shared
    @State private var importing = false
    @State private var message: String?

    var body: some View {
        List {
            Section {
                Button("Import a log file…") { importing = true }
                Toggle("Show spots on the map", isOn: $extras.showSpots)
                if !extras.spots.isEmpty { Button("Clear spots", role: .destructive) { extras.spots = [] } }
                if let message { Text(message).font(.caption) }
            } footer: {
                Text("WSJT-X ALL.TXT, JS8Call DIRECTED.TXT/ALL.TXT and JT65-HF logs: every station that sent a grid square (CQ … GRID, replies, JS8 GRID) is placed at its grid square.")
            }
            Section("Spots (\(extras.spots.count))") {
                ForEach(extras.spots) { s in
                    Button { onShowOnMap(CLLocationCoordinate2D(latitude: s.latitude, longitude: s.longitude), nil) } label: {
                        HStack { Text(s.callsign).font(.headline.monospaced()); Spacer(); Text("\(s.mode) · \(s.grid)").foregroundStyle(.secondary) }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("Digital-mode logs")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText, .text, .data], allowsMultipleSelection: true) { result in
            guard case let .success(urls) = result else { return }
            var added = 0
            for url in urls {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                guard let text = (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .isoLatin1)) else { continue }
                for spot in DigitalLogParser.spots(in: text) {
                    extras.spots.removeAll { $0.callsign == spot.callsign }
                    extras.spots.append(spot)
                    added += 1
                }
            }
            message = "Placed \(added) stations."
        }
    }
}

struct ImportedLayersView: View {
    @ObservedObject private var extras = MapExtras.shared
    @State private var importing = false
    @State private var problem: String?

    var body: some View {
        List {
            Section {
                Button("Import GPX, OSM or APRS .pos file…") { importing = true }
                if let problem { Text(problem).font(.caption).foregroundStyle(.red) }
            } footer: {
                Text("GPX tracks, routes and waypoints, OpenStreetMap XML ways, or APRS .pos waypoints are drawn over the map and kept until you remove them.")
            }
            Section("Layers") {
                ForEach($extras.layers) { $layer in
                    Toggle(isOn: $layer.visible) {
                        VStack(alignment: .leading) {
                            Text(layer.name)
                            Text("\(layer.lines.count) lines · \(layer.waypoints.count) waypoints").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { extras.layers.remove(atOffsets: $0) }
            }
        }
        .navigationTitle("Imported layers")
        .fileImporter(isPresented: $importing, allowedContentTypes: [UTType(filenameExtension: "gpx") ?? .xml, UTType(filenameExtension: "osm") ?? .xml, UTType(filenameExtension: "pos") ?? .data, .xml],
                      allowsMultipleSelection: true) { result in
            guard case let .success(urls) = result else { return }
            for url in urls {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                if url.pathExtension.lowercased() == "pos" {
                    do {
                        let maxBytes = 20_000_000
                        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                        guard size > 0, size <= maxBytes,
                              let text = String(data: try Data(contentsOf: url), encoding: .utf8) else {
                            problem = "Choose a UTF-8 APRS .pos file of up to 20 MB."
                            continue
                        }
                        let report = try ApplePositionFiles.shared.read(text: text)
                        guard !report.points.isEmpty else {
                            problem = report.problems.first ?? "No APRS positions found."
                            continue
                        }
                        let waypoints = report.points.map {
                            ImportedLayer.Waypoint(name: $0.callsign, latitude: $0.latitude, longitude: $0.longitude)
                        }
                        extras.layers.append(ImportedLayer(name: url.deletingPathExtension().lastPathComponent, waypoints: waypoints))
                        problem = report.invalidEntries > 0
                            ? "Skipped \(report.invalidEntries) malformed rows. \(report.problems.first ?? "")"
                            : nil
                    } catch {
                        problem = "Couldn’t import \(url.lastPathComponent)."
                    }
                    continue
                }
                guard let data = try? Data(contentsOf: url), data.count < 60_000_000,
                      let layer = LayerParser.parse(data, name: url.deletingPathExtension().lastPathComponent) else {
                    problem = "\(url.lastPathComponent) has no tracks, routes, waypoints or ways."
                    continue
                }
                extras.layers.append(layer)
                problem = nil
            }
        }
    }
}

extension View {
    /**
     A search field that stays in view. On iPhone and iPad a list's search field otherwise hides until the list
     is pulled down (and again when it scrolls), which makes it look missing; the Mac always shows it.
     */
    func alwaysSearchable(text: Binding<String>, prompt: String) -> some View {
        #if os(iOS)
        searchable(text: text, placement: .navigationBarDrawer(displayMode: .always), prompt: Text(prompt))
        #else
        searchable(text: text, prompt: Text(prompt))
        #endif
    }
}

/**
 What a search field matches. Plain text matches anywhere, ignoring case. With * (any run of characters) or
 ? (one character) the whole value must match: KC9* starts with KC9, *-9 ends in -9, Yaesu FT?D, *Kenwood*.
 */
struct SearchPattern {
    private let text: String
    private let regex: NSRegularExpression?

    init(_ query: String) {
        text = query.trimmingCharacters(in: .whitespaces)
        if text.contains("*") || text.contains("?") {
            let body = text.map { ch -> String in
                switch ch {
                case "*": return ".*"
                case "?": return "."
                default: return NSRegularExpression.escapedPattern(for: String(ch))
                }
            }.joined()
            regex = try? NSRegularExpression(pattern: "^" + body + "$", options: [.caseInsensitive])
        } else {
            regex = nil
        }
    }

    var isEmpty: Bool { text.isEmpty }

    func matches(_ value: String) -> Bool {
        if text.isEmpty { return true }
        if let regex {
            return regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil
        }
        return value.localizedCaseInsensitiveContains(text)
    }
}
