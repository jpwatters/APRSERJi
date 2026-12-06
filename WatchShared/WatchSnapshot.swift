import Foundation

/**
 What APRSERJi on the iPhone sends to the Apple Watch companion app, and the commands the Watch sends back.
 Shared by the iPhone and Watch targets. Kept small: WatchConnectivity's application context holds about 64 KB.
 */
struct WatchSnapshot: Codable, Equatable {
    struct Station: Codable, Equatable, Identifiable {
        var id: String { callsign }
        let callsign: String
        let latitude: Double
        let longitude: Double
        /** "station", "weather", "object" or "item". */
        let kind: String
        let comment: String
        let heard: Date
        /** Distance from my position, already in the iPhone's units ("2.4 mi"). */
        let distanceText: String
        let distanceMeters: Double
        /** True bearing from my position, 0–360°. */
        let bearing: Double
        let speedText: String?
        let canMessage: Bool
    }

    struct Message: Codable, Equatable, Identifiable {
        let id: Int64
        let outgoing: Bool
        let body: String
        let time: Date
        /** QUEUED, SENDING, WAITING, ACKNOWLEDGED, REJECTED, NO_ACK or SENT; empty for incoming. */
        let status: String
    }

    struct Conversation: Codable, Equatable, Identifiable {
        var id: String { peer }
        let peer: String
        let unread: Int
        /** Oldest first; the last few messages. */
        let messages: [Message]
    }

    var callsign = ""
    /** "Verified", "Receiving", "Connecting", "Reconnecting" or "Disconnected". */
    var connection = "Disconnected"
    var canSend = false
    var latitude: Double?
    var longitude: Double?
    var stations: [Station] = []
    var conversations: [Conversation] = []
    /** OFF, NOT_CONNECTED, NOT_VERIFIED, NO_POSITION, LOW_ACCURACY, SCHEDULED, WATCHING, TOO_SOON, SENT or FAILED. */
    var beaconState = "OFF"
    var lastBeacon: Date?
    var nextBeacon: Date?
    var sent = Date()

    static let contextKey = "snapshot"

    func encoded() -> [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return [Self.contextKey: data]
    }

    init() {}

    init?(_ dictionary: [String: Any]) {
        guard let data = dictionary[Self.contextKey] as? Data,
              let value = try? JSONDecoder().decode(WatchSnapshot.self, from: data) else { return nil }
        self = value
    }

    /** Plain words for [beaconState]. */
    static func beaconText(_ state: String) -> String {
        switch state {
        case "OFF": return "Beaconing is off"
        case "NOT_CONNECTED": return "Not connected"
        case "NOT_VERIFIED": return "Waiting for passcode check"
        case "NO_POSITION": return "No GPS position"
        case "LOW_ACCURACY": return "GPS not accurate enough"
        case "SCHEDULED": return "Scheduled"
        case "WATCHING": return "Watching movement"
        case "TOO_SOON": return "Too soon since last beacon"
        case "SENT": return "Beacon sent"
        case "FAILED": return "Last beacon failed"
        default: return state.capitalized
        }
    }

    static func deliveryText(_ status: String) -> String {
        switch status {
        case "QUEUED": return "Queued"
        case "SENDING": return "Sending"
        case "WAITING": return "Waiting for ack"
        case "ACKNOWLEDGED": return "Acked"
        case "REJECTED": return "Rejected"
        case "NO_ACK": return "No ack"
        case "SENT": return "Sent"
        default: return status.capitalized
        }
    }
}

/** One Beacon now from the Watch, with the Watch's own position when it has one. */
struct BeaconRequest: Equatable {
    var id = UUID().uuidString
    var latitude: Double?
    var longitude: Double?
    var accuracy: Double?
    var time: Date?
}

/** The iPhone's answer to a Beacon now: sent, or why not. */
struct BeaconResult: Equatable {
    static let key = "beaconResult"
    let id: String
    let ok: Bool
    let detail: String

    var dictionary: [String: Any] { [Self.key: id, "ok": ok, "detail": detail] }

    init(id: String, ok: Bool, detail: String) {
        self.id = id; self.ok = ok; self.detail = detail
    }

    init?(_ dictionary: [String: Any]) {
        guard let id = dictionary[Self.key] as? String else { return nil }
        self.init(id: id, ok: dictionary["ok"] as? Bool ?? false, detail: dictionary["detail"] as? String ?? "")
    }
}

/** A request from the Watch, carried in a WatchConnectivity message or user-info transfer. */
enum WatchCommand {
    static let key = "command"

    case beaconNow(BeaconRequest)
    case send(to: String, text: String)
    case markRead(peer: String)
    case refresh

    var dictionary: [String: Any] {
        switch self {
        case .beaconNow(let r):
            var d: [String: Any] = [Self.key: "beacon", "id": r.id]
            if let v = r.latitude { d["lat"] = v }
            if let v = r.longitude { d["lon"] = v }
            if let v = r.accuracy { d["acc"] = v }
            if let v = r.time { d["time"] = v.timeIntervalSince1970 }
            return d
        case .send(let to, let text): return [Self.key: "send", "to": to, "text": text]
        case .markRead(let peer): return [Self.key: "read", "peer": peer]
        case .refresh: return [Self.key: "refresh"]
        }
    }

    init?(_ dictionary: [String: Any]) {
        switch dictionary[Self.key] as? String {
        case "beacon":
            var r = BeaconRequest()
            if let id = dictionary["id"] as? String { r.id = id }
            r.latitude = dictionary["lat"] as? Double
            r.longitude = dictionary["lon"] as? Double
            r.accuracy = dictionary["acc"] as? Double
            r.time = (dictionary["time"] as? Double).map { Date(timeIntervalSince1970: $0) }
            self = .beaconNow(r)
        case "send":
            guard let to = dictionary["to"] as? String, let text = dictionary["text"] as? String else { return nil }
            self = .send(to: to, text: text)
        case "read":
            guard let peer = dictionary["peer"] as? String else { return nil }
            self = .markRead(peer: peer)
        case "refresh": self = .refresh
        default: return nil
        }
    }
}
