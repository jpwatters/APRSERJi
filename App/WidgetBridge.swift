#if os(iOS)
import WidgetKit

/**
 Hands the widgets a fresh snapshot as APRSERJi runs. The Watch companion's loop builds the snapshot once a
 second; this saves it and asks WidgetKit to redraw: within seconds when the connection, unread count or last
 beacon changes, otherwise at most every five minutes (WidgetKit limits how often an app may reload widgets).
 */
@MainActor
enum WidgetBridge {
    static var available: Bool { WidgetStore.fileURL != nil }
    private static var lastSaved: WatchSnapshot?
    private static var lastReload = Date.distantPast

    static func publish(_ snapshot: WatchSnapshot) {
        var compare = snapshot
        compare.sent = lastSaved?.sent ?? snapshot.sent
        let changed = compare != lastSaved
        let elapsed = Date().timeIntervalSince(lastReload)
        let important = lastSaved == nil || snapshot.connection != lastSaved?.connection
            || snapshot.unreadCount != lastSaved?.unreadCount || snapshot.lastBeacon != lastSaved?.lastBeacon
            || snapshot.callsign != lastSaved?.callsign
        guard (changed && (elapsed >= 300 || (important && elapsed >= 5))) || elapsed >= 900 else { return }
        guard WidgetStore.save(snapshot) else { return }
        lastSaved = snapshot
        lastReload = Date()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
#endif
