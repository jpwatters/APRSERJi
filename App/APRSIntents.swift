import AppIntents
import AprsCore
import CoreLocation
import Foundation

/**
 Siri and Shortcuts actions: beacon now, send an APRS message, read new messages, and list nearby stations.
 They run inside APRSERJi without opening its window (iOS starts the app in the background when needed), so
 they work from Siri on the iPhone, iPad, Mac and Apple Watch, and from the Shortcuts app.
 */
struct BeaconNowIntent: AppIntent {
    static let title: LocalizedStringResource = "Beacon Now"
    static let description = IntentDescription("Sends your APRS position once, using the saved callsign and passcode.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        #if os(iOS)
        let result = await WatchCompanion.shared.beaconForIntent()
        return .result(dialog: IntentDialog(stringLiteral: result.ok ? result.detail : "No beacon: \(result.detail)."))
        #else
        let model = AprsModel.shared
        guard model.running, let core = model.core else {
            return .result(dialog: "APRSERJi isn't connected. Connect first, then beacon.")
        }
        let before = core.lastBeaconMillis
        core.beaconNow()
        let started = Date()
        while Date().timeIntervalSince(started) < 15 {
            try? await Task.sleep(for: .milliseconds(500))
            if core.lastBeaconMillis > before { return .result(dialog: "Beacon sent.") }
        }
        return .result(dialog: IntentDialog(stringLiteral: "No beacon: \(WatchSnapshot.beaconText(core.beaconState))."))
        #endif
    }
}

struct SendAPRSMessageIntent: AppIntent {
    static let title: LocalizedStringResource = "Send APRS Message"
    static let description = IntentDescription("Sends an APRS message to a callsign. It goes out when APRSERJi is connected.")

    @Parameter(title: "To", description: "The callsign, such as W9ABC-9",
               requestValueDialog: IntentDialog("Which callsign?"))
    var recipient: String

    @Parameter(title: "Message", requestValueDialog: IntentDialog("What's the message?"))
    var message: String

    static var parameterSummary: some ParameterSummary {
        Summary("Send \(\.$message) to \(\.$recipient)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = AprsModel.shared
        guard let core = model.core else { return .result(dialog: "APRSERJi couldn't open its message storage.") }
        let account = normalizedCallsign(UserDefaults.standard.string(forKey: "callsign") ?? "")
        // Siri may hear "W9ABC dash 9" or add spaces; keep letters, digits and the SSID dash.
        let peer = normalizedCallsign(recipient.uppercased().replacingOccurrences(of: " DASH ", with: "-")
            .filter { $0.isLetter || $0.isNumber || $0 == "-" })
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard AprsProtocol.shared.validCallsign(value: account) else {
            return .result(dialog: "Set your callsign in APRSERJi first.")
        }
        guard AprsProtocol.shared.validCallsign(value: peer), peer != account else {
            return .result(dialog: IntentDialog(stringLiteral: "\(recipient) isn't a callsign APRSERJi can message."))
        }
        guard AprsMessages.shared.validLongText(text: text) else {
            return .result(dialog: "The message can be up to 300 printable characters, without { | or ~.")
        }
        try await core.enqueue(account: account, peer: peer, body: text)
        return .result(dialog: IntentDialog(stringLiteral: model.running
            ? "Sending to \(peer)."
            : "Queued for \(peer). It goes out when APRSERJi connects."))
    }
}

struct ReadAPRSMessagesIntent: AppIntent {
    static let title: LocalizedStringResource = "Read New APRS Messages"
    static let description = IntentDescription("Reads your unread APRS messages, newest first.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let core = AprsModel.shared.core else { return .result(dialog: "APRSERJi couldn't open its message storage.") }
        let account = normalizedCallsign(UserDefaults.standard.string(forKey: "callsign") ?? "")
        guard AprsProtocol.shared.validCallsign(value: account) else { return .result(dialog: "Set your callsign in APRSERJi first.") }
        var unread: [(peer: String, body: String, time: Int64)] = []
        for peer in (try await core.conversations(account: account)).prefix(20) {
            let rows = try await core.messages(account: account, peer: peer)
            unread += rows.filter { $0.unread && !$0.outgoing }.map { (peer, $0.body, $0.time) }
        }
        guard !unread.isEmpty else { return .result(dialog: "No new APRS messages.") }
        let newest = unread.sorted { $0.time > $1.time }
        let spoken = newest.prefix(3).map { "From \(spell($0.peer)): \($0.body)" }.joined(separator: ". ")
        let more = newest.count > 3 ? " And \(newest.count - 3) more." : ""
        let count = newest.count == 1 ? "One new message." : "\(newest.count) new messages."
        return .result(dialog: IntentDialog(stringLiteral: "\(count) \(spoken).\(more)"))
    }
}

struct NearbyStationsIntent: AppIntent {
    static let title: LocalizedStringResource = "Nearby APRS Stations"
    static let description = IntentDescription("Lists the APRS stations closest to you, with distance and direction.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let lines = nearbyLines(limit: 4)
        guard !lines.isEmpty else {
            return .result(dialog: "APRSERJi hasn't heard any stations near you yet. Open it and connect first.")
        }
        return .result(dialog: IntentDialog(stringLiteral: "Nearest stations: " + lines.joined(separator: "; ") + "."))
    }

    /** From the running app's stations, or (iPhone and iPad) the widgets' snapshot from the last half hour. */
    @MainActor
    private func nearbyLines(limit: Int) -> [String] {
        let model = AprsModel.shared
        let d = UserDefaults.standard
        let own = normalizedCallsign(d.string(forKey: "callsign") ?? "")
        if !model.stations.isEmpty, let origin = GPSTracker.lastKnown(d) ?? BeaconSync.fixedCoordinate(d) {
            let metric = d.bool(forKey: "useMetric")
            return model.stations.filter { $0.callsign != own }
                .map { s -> (StationDetail, Double, Double) in
                    let at = CLLocationCoordinate2D(latitude: s.latitude, longitude: s.longitude)
                    return (s, Geo.distance(origin, at), Geo.bearing(from: origin, to: at))
                }
                .sorted { $0.1 < $1.1 }
                .prefix(limit)
                .map { "\(spell($0.0.callsign)), \(Units.distance($0.1, metric: metric)) \(WatchSnapshot.compass($0.2))" }
        }
        #if os(iOS)
        if let snapshot = WidgetStore.load(), Date().timeIntervalSince(snapshot.sent) < 1800 {
            return snapshot.stations.prefix(limit).map {
                "\(spell($0.callsign)), \($0.distanceText) \(WatchSnapshot.compass($0.bearing))"
            }
        }
        #endif
        return []
    }
}

/** "W9ABC-9" read as "W 9 A B C dash 9", so Siri doesn't try to pronounce callsigns as words. */
private func spell(_ callsign: String) -> String {
    callsign.map { $0 == "-" ? "dash" : String($0) }.joined(separator: " ")
}

struct APRSERJiShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: BeaconNowIntent(), phrases: [
            "Beacon now with \(.applicationName)",
            "Send my position with \(.applicationName)",
            "\(.applicationName) beacon",
        ], shortTitle: "Beacon Now", systemImageName: "dot.radiowaves.up.forward")
        AppShortcut(intent: SendAPRSMessageIntent(), phrases: [
            "Send an APRS message with \(.applicationName)",
            "Send a message with \(.applicationName)",
        ], shortTitle: "Send Message", systemImageName: "paperplane")
        AppShortcut(intent: ReadAPRSMessagesIntent(), phrases: [
            "Read my messages in \(.applicationName)",
            "Do I have new messages in \(.applicationName)",
        ], shortTitle: "Read Messages", systemImageName: "envelope")
        AppShortcut(intent: NearbyStationsIntent(), phrases: [
            "Which stations are near me in \(.applicationName)",
            "Nearby stations in \(.applicationName)",
        ], shortTitle: "Nearby Stations", systemImageName: "mappin.and.ellipse")
    }
}
