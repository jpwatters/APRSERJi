#if os(iOS)
import AprsCore
import CoreLocation
import Foundation
import UIKit
import WatchConnectivity

/**
 The iPhone end of the Apple Watch companion app. Once a second the map's loop calls [tick], which sends the
 Watch a small snapshot (nearest stations, recent conversations, beacon status) whenever something changed, and
 carries out what the Watch asked for (beacon now, send a message, mark a conversation read).

 Beacon now also works when APRSERJi isn't open: the Watch's message launches the app in the background, and
 [beaconInBackground] connects with the saved passcode, sends one beacon from the Watch's position (or the
 fixed one), and disconnects. Either way the Watch is told whether the beacon went out.
 */
@MainActor
final class WatchCompanion: NSObject {
    static let shared = WatchCompanion()

    private var session: WCSession?
    /** Commands from the Watch, run on the next tick where the APRS core is at hand. */
    private var pending: [WatchCommand] = []
    private var conversations: [WatchSnapshot.Conversation] = []
    private var loadedRevision: Int64 = -1
    private var loading = false
    private var lastSent: WatchSnapshot?
    private var lastSentAt = Date.distantPast
    private var forceSend = false
    /** When the map's loop last ran: if it hasn't for a few seconds, the app is in the background. */
    private var lastTick = Date.distantPast
    /** A Beacon now that the open app passed to the engine: its id, the last beacon time before it, and when. */
    private var awaitingBeacon: (id: String, before: Int64, since: Date)?
    /** Beacon now requests being handled or answered, by id, so a repeated request isn't beaconed twice. */
    private var beaconsInProgress: Set<String> = []
    private var beaconResults: [String: BeaconResult] = [:]

    private static let stationLimit = 25
    private static let conversationLimit = 8
    private static let messagesPerConversation = 12

    override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
        self.session = session
    }

    private var watchReady: Bool {
        guard let session, session.activationState == .activated else { return false }
        return session.isPaired && session.isWatchAppInstalled
    }

    private var appIsRunningItsLoop: Bool { Date().timeIntervalSince(lastTick) < 3 }

    func tick(core: AppleAprs, account: String, canSend: Bool, connection: String,
              stations: [StationDetail], origin: CLLocationCoordinate2D?, revision: Int64) {
        lastTick = Date()
        let commands = pending
        pending = []
        for command in commands { run(command, core: core, account: account) }
        checkAwaitedBeacon(core: core)
        // The same snapshot feeds the Watch and the widgets (which also reach Apple HomeView); iPad has no Watch.
        let toWatch = session != nil && watchReady
        guard toWatch || WidgetBridge.available else { return }

        if revision != loadedRevision && !loading && AprsProtocol.shared.validCallsign(value: account) {
            loading = true
            Task { [weak self] in
                let loaded = await Self.loadConversations(core: core, account: account)
                guard let self else { return }
                self.loading = false
                if let loaded {
                    self.conversations = loaded
                    self.loadedRevision = revision
                }
            }
        }

        var snapshot = WatchSnapshot()
        snapshot.callsign = account
        snapshot.connection = connection
        snapshot.canSend = canSend
        snapshot.latitude = origin?.latitude
        snapshot.longitude = origin?.longitude
        snapshot.stations = Self.nearest(stations, from: origin, own: account)
        snapshot.conversations = conversations
        snapshot.beaconState = core.beaconState
        snapshot.lastBeacon = core.lastBeaconMillis > 0 ? Date(timeIntervalSince1970: Double(core.lastBeaconMillis) / 1000) : nil
        snapshot.nextBeacon = core.nextBeaconMillis > 0 ? Date(timeIntervalSince1970: Double(core.nextBeaconMillis) / 1000) : nil
        WidgetBridge.publish(snapshot)
        guard toWatch else { return }

        // Send when something changed, at most every 3 seconds (and at least every 2 minutes so ages stay fresh).
        var compare = snapshot
        compare.sent = lastSent?.sent ?? snapshot.sent
        let changed = compare != lastSent
        let elapsed = Date().timeIntervalSince(lastSentAt)
        guard forceSend || (changed && elapsed >= 3) || elapsed >= 120 else { return }
        forceSend = false
        snapshot.sent = Date()
        do {
            try session?.updateApplicationContext(snapshot.encoded())
            lastSent = snapshot
            lastSentAt = Date()
        } catch {
            // The Watch isn't reachable right now; try again on a later tick.
        }
    }

    private func run(_ command: WatchCommand, core: AppleAprs, account: String) {
        switch command {
        case .beaconNow(let request):
            awaitingBeacon = (request.id, core.lastBeaconMillis, Date())
            core.beaconNow()
            forceSend = true
        case .send(let to, let text):
            let peer = normalizedCallsign(to)
            guard AprsProtocol.shared.validCallsign(value: account), AprsProtocol.shared.validCallsign(value: peer),
                  peer != account, AprsMessages.shared.validLongText(text: text) else { return }
            Task {
                try? await core.enqueue(account: account, peer: peer, body: text)
                self.loadedRevision = -1
                self.forceSend = true
            }
        case .markRead(let peer):
            Task {
                try? await core.markRead(account: account, peer: normalizedCallsign(peer))
                self.loadedRevision = -1
            }
        case .refresh:
            forceSend = true
        }
    }

    /** Tells the Watch once the open app's beacon has gone out, or after 20 seconds why it hasn't. */
    private func checkAwaitedBeacon(core: AppleAprs) {
        guard let waiting = awaitingBeacon else { return }
        if core.lastBeaconMillis > waiting.before {
            awaitingBeacon = nil
            report(BeaconResult(id: waiting.id, ok: true, detail: Self.sentText(core.lastBeaconMillis)))
        } else if Date().timeIntervalSince(waiting.since) > 20 {
            awaitingBeacon = nil
            report(BeaconResult(id: waiting.id, ok: false, detail: WatchSnapshot.beaconText(core.beaconState)))
        }
    }

    private static func sentText(_ millis: Int64) -> String {
        "Beacon sent at " + Date(timeIntervalSince1970: Double(millis) / 1000).formatted(date: .omitted, time: .shortened)
    }

    /** Sends a Beacon now result to the Watch: right away if it's listening, otherwise queued for it. */
    private func report(_ result: BeaconResult) {
        beaconsInProgress.remove(result.id)
        beaconResults[result.id] = result
        guard let session, session.activationState == .activated else { return }
        if session.isReachable {
            session.sendMessage(result.dictionary, replyHandler: nil) { _ in
                session.transferUserInfo(result.dictionary)
            }
        } else {
            session.transferUserInfo(result.dictionary)
        }
    }

    // MARK: Beacon now while the app is in the background

    /** Beacon now for Siri and Shortcuts: connects just for it when the app isn't connected, as for the Watch. */
    func beaconForIntent() async -> BeaconResult {
        var taskId = UIBackgroundTaskIdentifier.invalid
        taskId = UIApplication.shared.beginBackgroundTask(withName: "Beacon now from Siri") {
            UIApplication.shared.endBackgroundTask(taskId)
        }
        defer { UIApplication.shared.endBackgroundTask(taskId) }
        return await Self.backgroundBeacon(BeaconRequest())
    }

    /**
     Connects with the saved passcode (unless already connected), beacons once and disconnects again if it
     connected, all within the time iOS gives an app woken in the background.
     */
    private func beaconInBackground(_ request: BeaconRequest) {
        var taskId = UIBackgroundTaskIdentifier.invalid
        taskId = UIApplication.shared.beginBackgroundTask(withName: "Beacon now from the Watch") {
            UIApplication.shared.endBackgroundTask(taskId)
        }
        Task {
            let result = await Self.backgroundBeacon(request)
            report(result)
            UIApplication.shared.endBackgroundTask(taskId)
        }
    }

    private static func backgroundBeacon(_ request: BeaconRequest) async -> BeaconResult {
        func fail(_ text: String) -> BeaconResult { BeaconResult(id: request.id, ok: false, detail: text) }
        let model = AprsModel.shared
        guard let core = model.core else { return fail("APRSERJi couldn't open its storage on the iPhone") }
        let d = UserDefaults.standard
        let account = normalizedCallsign(d.string(forKey: "callsign") ?? "")
        guard AprsProtocol.shared.validCallsign(value: account) else { return fail("No callsign set on the iPhone") }
        guard let passcode = PortableSettingsDisk.load(for: account) else {
            return fail("No saved passcode: connect once with Enable sending on the iPhone")
        }

        // Where to beacon from: the fixed position if Setup says so, otherwise the Watch's fix, or a recent
        // GPS fix from the iPhone.
        core.setStation(callsign: account)
        BeaconSync.apply(core: core, gps: GPSTracker(), defaults: d)
        let source = BeaconSource(rawValue: d.string(forKey: "beaconSource") ?? "") ?? .gps
        var position: CLLocationCoordinate2D?
        if source == .fixed {
            position = BeaconSync.fixedCoordinate(d)
            if position == nil { return fail("Setup's fixed position isn't valid") }
        } else if let lat = request.latitude, let lon = request.longitude, let time = request.time,
                  Date().timeIntervalSince(time) < 120 {
            position = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            core.updateBeaconPosition(latitude: lat, longitude: lon, accuracyMeters: max(0, request.accuracy ?? 50),
                                      timeMillis: Int64(Date().timeIntervalSince1970 * 1000), speedKnots: -1,
                                      courseDegrees: -1, altitudeMeters: .nan, moving: false)
        } else if let last = GPSTracker.lastKnown(d), Date().timeIntervalSince1970 - d.double(forKey: "lastFixTime") < 600 {
            position = last
            core.updateBeaconPosition(latitude: last.latitude, longitude: last.longitude, accuracyMeters: 50,
                                      timeMillis: Int64(d.double(forKey: "lastFixTime") * 1000), speedKnots: -1,
                                      courseDegrees: -1, altitudeMeters: .nan, moving: false)
        }
        guard let here = position else { return fail("No position: the Watch had no fix and the iPhone has none from the last 10 minutes") }
        core.setOwnPosition(latitude: here.latitude, longitude: here.longitude, altitudeMeters: .nan, valid: true)

        // Connect, unless the app already is. A small receive area: this connection is only for the beacon.
        var connectedHere = false
        if !model.running {
            let host = (d.string(forKey: "server") ?? "rotate.aprs2.net").trimmingCharacters(in: .whitespaces)
            let port = Int32((d.string(forKey: "port") ?? "14580").trimmingCharacters(in: .whitespaces)) ?? 14580
                        guard model.connect(account: account, passcode: passcode, host: host, port: port,
                                areas: [CoverageArea(name: "GPS", coordinate: here, radiusMiles: 25)], watch: []) else {
                return fail("Couldn't start the APRS-IS connection")
            }
            connectedHere = true
        }
        defer {
            if connectedHere && UIApplication.shared.applicationState == .background { model.disconnect() }
        }
        let deadline = Date().addingTimeInterval(20)
        while core.connectionState != "VERIFIED" && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(500))
        }
        guard core.connectionState == "VERIFIED" else { return fail("The APRS-IS server didn't verify the passcode in time") }

        // The core's beacon loop runs once a second: give it a few rounds before trusting its state.
        let before = core.lastBeaconMillis
        let started = Date()
        core.beaconNow()
        while Date().timeIntervalSince(started) < 15 {
            try? await Task.sleep(for: .milliseconds(500))
            if core.lastBeaconMillis > before {
                return BeaconResult(id: request.id, ok: true, detail: sentText(core.lastBeaconMillis))
            }
            if Date().timeIntervalSince(started) > 3,
               ["OFF", "NO_POSITION", "LOW_ACCURACY", "TOO_SOON"].contains(core.beaconState) {
                return fail(WatchSnapshot.beaconText(core.beaconState))
            }
        }
        return fail(WatchSnapshot.beaconText(core.beaconState))
    }

    // MARK: Snapshot

    private static func loadConversations(core: AppleAprs, account: String) async -> [WatchSnapshot.Conversation]? {
        guard let peers = try? await core.conversations(account: account) else { return nil }
        var result: [WatchSnapshot.Conversation] = []
        for peer in peers.prefix(conversationLimit) {
            guard let rows = try? await core.messages(account: account, peer: peer) else { continue }
            let recent = rows.suffix(messagesPerConversation).map { row in
                WatchSnapshot.Message(id: row.id, outgoing: row.outgoing, body: row.body,
                                      time: Date(timeIntervalSince1970: Double(row.time) / 1000),
                                      status: row.outgoing ? row.status : "")
            }
            result.append(WatchSnapshot.Conversation(peer: peer, unread: rows.filter { $0.unread && !$0.outgoing }.count,
                                                     messages: Array(recent)))
        }
        return result
    }

    private static func nearest(_ stations: [StationDetail], from origin: CLLocationCoordinate2D?,
                                own: String) -> [WatchSnapshot.Station] {
        guard let origin else { return [] }
        let metric = UserDefaults.standard.bool(forKey: "useMetric")
        return stations
            .filter { $0.callsign != own }
            .map { station -> (StationDetail, CLLocationCoordinate2D, Double) in
                let where_ = CLLocationCoordinate2D(latitude: station.latitude, longitude: station.longitude)
                return (station, where_, Geo.distance(origin, where_))
            }
            .sorted { $0.2 < $1.2 }
            .prefix(stationLimit)
            .map { station, coordinate, meters in
                let knots = station.speedKnots?.doubleValue ?? 0
                return WatchSnapshot.Station(
                    callsign: station.callsign, latitude: coordinate.latitude, longitude: coordinate.longitude,
                    kind: station.kind, comment: String(station.comment.prefix(60)), heard: station.heardAt,
                    distanceText: Units.distance(meters, metric: metric), distanceMeters: meters,
                    bearing: Geo.bearing(from: origin, to: coordinate),
                    speedText: knots >= 1 ? Units.speed(knots: knots, metric: metric) : nil,
                    canMessage: station.canMessage)
            }
    }

    fileprivate func receive(_ dictionary: [String: Any]) {
        guard let command = WatchCommand(dictionary) else { return }
        if case .beaconNow(let request) = command {
            // A repeat of a request already answered gets the same answer; one still being handled is ignored.
            if let done = beaconResults[request.id] { report(done); return }
            guard !beaconsInProgress.contains(request.id) else { return }
            beaconsInProgress.insert(request.id)
            if !appIsRunningItsLoop {
                beaconInBackground(request)
                return
            }
        }
        pending.append(command)
    }
}

extension WatchCompanion: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        Task { @MainActor in self.forceSend = true }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // A different Watch was paired; start a session with it.
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.forceSend = true }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        Task { @MainActor in self.receive(message) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        Task { @MainActor in self.receive(message) }
        // Tells the Watch the iPhone has the request; the beacon's result follows in its own message.
        replyHandler(["accepted": message["id"] as? String ?? ""])
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        Task { @MainActor in self.receive(userInfo) }
    }
}
#endif
