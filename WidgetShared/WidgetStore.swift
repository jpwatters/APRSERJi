import Foundation

/**
 The snapshot APRSERJi on iPhone and iPad shares with its widgets (Home Screen, Lock Screen, and Apple HomeView,
 which shows a connected iPhone's or iPad's small widgets). It is the same summary the Apple Watch gets: callsign,
 connection, beacon state, the nearest stations and recent conversations, written to the app group's container.
 */
enum WidgetStore {
    static let appGroup = "group.com.kc9kko.APRSERJi"
    static let kind = (status: "APRSERJiStatus", nearby: "APRSERJiNearby", messages: "APRSERJiMessages")

    static var fileURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("widget-snapshot.json")
    }

    static func load() -> WatchSnapshot? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        return try? decoder.decode(WatchSnapshot.self, from: data)
    }

    @discardableResult
    static func save(_ snapshot: WatchSnapshot) -> Bool {
        guard let url = fileURL, let data = try? JSONEncoder().encode(snapshot) else { return false }
        return (try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }
}

extension WatchSnapshot {
    var unreadCount: Int { conversations.reduce(0) { $0 + $1.unread } }

    /** The newest incoming message across conversations, with who sent it. */
    var latestIncoming: (peer: String, message: Message)? {
        conversations.compactMap { conversation in
            conversation.messages.last(where: { !$0.outgoing }).map { (conversation.peer, $0) }
        }
        .max { $0.1.time < $1.1.time }
    }

    /** "N", "NE", … for a true bearing. */
    static func compass(_ degrees: Double) -> String {
        let points = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let index = Int(((degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) + 22.5) / 45) % 8
        return points[index]
    }
}
