import SwiftUI
import WidgetKit

/**
 APRSERJi's widgets for iPhone and iPad: station status, nearest stations and the latest messages. The app writes
 a small snapshot to the shared app group as it runs (WidgetStore); the widgets only draw it. Apple HomeView shows
 a connected iPhone's or iPad's small widgets, so every widget has a small size.
 */
@main
struct APRSERJiWidgets: WidgetBundle {
    var body: some Widget {
        StatusWidget()
        NearbyWidget()
        MessagesWidget()
    }
}

// MARK: Timeline

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WatchSnapshot?
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { SnapshotEntry(date: .now, snapshot: .preview) }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(date: .now, snapshot: context.isPreview ? (WidgetStore.load() ?? .preview) : WidgetStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        // The app asks for a reload when something changes; this only keeps the "updated" age honest.
        let entry = SnapshotEntry(date: .now, snapshot: WidgetStore.load())
        completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(15 * 60))))
    }
}

// MARK: Widgets

struct StatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetStore.kind.status, provider: SnapshotProvider()) { entry in
            StatusView(entry: entry).containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("APRS status")
        .description("Your callsign, the APRS-IS connection, your last beacon and unread messages.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

struct NearbyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetStore.kind.nearby, provider: SnapshotProvider()) { entry in
            NearbyView(entry: entry).containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Nearby APRS stations")
        .description("The stations closest to you, with distance and direction.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct MessagesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetStore.kind.messages, provider: SnapshotProvider()) { entry in
            MessagesView(entry: entry).containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("APRS messages")
        .description("The latest APRS messages and how many are unread.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: Views

private struct Header: View {
    let snapshot: WatchSnapshot
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(connectionColor(snapshot.connection)).frame(width: 8, height: 8)
            Text(snapshot.callsign.isEmpty ? "APRSERJi" : snapshot.callsign)
                .font(.caption.bold().monospaced())
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }
}

private struct UpdatedLine: View {
    let snapshot: WatchSnapshot
    var body: some View {
        // Older than half an hour: the app has stopped updating (closed, or suspended in the background).
        if Date().timeIntervalSince(snapshot.sent) > 1800 {
            Text("As of \(snapshot.sent, style: .time)").font(.caption2).foregroundStyle(.orange)
        } else {
            Text("Updated \(snapshot.sent, style: .relative) ago").font(.caption2).foregroundStyle(.secondary)
        }
    }
}

private struct EmptyState: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("APRSERJi", systemImage: "antenna.radiowaves.left.and.right").font(.caption.bold())
            Text("Open APRSERJi on this iPhone or iPad to fill in this widget.")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct StatusView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let s = entry.snapshot {
            switch family {
            case .accessoryInline:
                Text("\(s.callsign) · \(s.connection)\(s.unreadCount > 0 ? " · \(s.unreadCount) unread" : "")")
            case .accessoryRectangular:
                VStack(alignment: .leading) {
                    Text(s.callsign).font(.headline.monospaced())
                    Text(s.connection)
                    Text(s.unreadCount > 0 ? "\(s.unreadCount) unread" : WatchSnapshot.beaconText(s.beaconState))
                }
            default:
                VStack(alignment: .leading, spacing: 6) {
                    Header(snapshot: s)
                    Text(s.connection).font(.headline)
                    Label(beaconLine(s), systemImage: "dot.radiowaves.up.forward")
                        .font(.caption).lineLimit(2)
                    Label(s.unreadCount == 1 ? "1 unread message" : "\(s.unreadCount) unread messages",
                          systemImage: s.unreadCount > 0 ? "envelope.badge" : "envelope")
                        .font(.caption)
                        .foregroundStyle(s.unreadCount > 0 ? Color.accentColor : Color.secondary)
                    if family == .systemMedium {
                        Label("\(s.stations.count) stations nearby", systemImage: "mappin.and.ellipse").font(.caption)
                    }
                    Spacer(minLength: 0)
                    UpdatedLine(snapshot: s)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            EmptyState()
        }
    }

    private func beaconLine(_ s: WatchSnapshot) -> String {
        if let last = s.lastBeacon {
            return "Beacon \(last.formatted(date: .omitted, time: .shortened))"
        }
        return WatchSnapshot.beaconText(s.beaconState)
    }
}

struct NearbyView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let s = entry.snapshot {
            let count = family == .systemLarge ? 9 : (family == .systemMedium ? 4 : 3)
            VStack(alignment: .leading, spacing: 4) {
                Header(snapshot: s)
                if s.stations.isEmpty {
                    Text("No stations heard yet").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(s.stations.prefix(count)) { station in
                    HStack(spacing: 6) {
                        Image(systemName: icon(station.kind)).font(.caption2).foregroundStyle(.secondary).frame(width: 12)
                        Text(station.callsign).font(.caption.monospaced()).lineLimit(1)
                        Spacer(minLength: 2)
                        Text(family == .systemSmall ? station.distanceText
                             : "\(station.distanceText) \(WatchSnapshot.compass(station.bearing))")
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                UpdatedLine(snapshot: s)
            }
        } else {
            EmptyState()
        }
    }

    private func icon(_ kind: String) -> String {
        switch kind {
        case "weather": return "cloud.sun"
        case "object", "item": return "flag"
        default: return "mappin"
        }
    }
}

struct MessagesView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let s = entry.snapshot {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Header(snapshot: s)
                    if s.unreadCount > 0 {
                        Text("\(s.unreadCount)").font(.caption2.bold()).foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Capsule().fill(.red))
                    }
                }
                if family == .systemSmall {
                    if let latest = s.latestIncoming {
                        Text(latest.peer).font(.caption.bold().monospaced())
                        Text(latest.message.body).font(.caption).lineLimit(4)
                        Text(latest.message.time, style: .relative).font(.caption2).foregroundStyle(.secondary)
                    } else {
                        Text("No messages").font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    let rows = s.conversations
                        .compactMap { c in c.messages.last.map { (c.peer, c.unread, $0) } }
                        .sorted { $0.2.time > $1.2.time }
                        .prefix(family == .systemLarge ? 6 : 2)
                    if rows.isEmpty { Text("No messages").font(.caption).foregroundStyle(.secondary) }
                    ForEach(Array(rows), id: \.0) { peer, unread, message in
                        VStack(alignment: .leading, spacing: 1) {
                            HStack {
                                Text(peer).font(.caption.bold().monospaced())
                                if unread > 0 { Circle().fill(.red).frame(width: 6, height: 6) }
                                Spacer()
                                Text(message.time, style: .time).font(.caption2).foregroundStyle(.secondary)
                            }
                            Text((message.outgoing ? "You: " : "") + message.body).font(.caption).lineLimit(2)
                        }
                    }
                }
                Spacer(minLength: 0)
                UpdatedLine(snapshot: s)
            }
        } else {
            EmptyState()
        }
    }
}

private func connectionColor(_ status: String) -> Color {
    switch status {
    case "Verified": return .green
    case "Receiving": return .blue
    case "Disconnected": return .gray
    default: return .orange
    }
}

extension WatchSnapshot {
    /** Made-up content for the widget gallery. */
    static var preview: WatchSnapshot {
        var s = WatchSnapshot()
        s.callsign = "N0CALL-9"
        s.connection = "Verified"
        s.beaconState = "SCHEDULED"
        s.lastBeacon = .now.addingTimeInterval(-300)
        s.stations = [
            .init(callsign: "W9ABC-9", latitude: 0, longitude: 0, kind: "station", comment: "", heard: .now,
                  distanceText: "1.2 mi", distanceMeters: 1930, bearing: 45, speedText: nil, canMessage: true),
            .init(callsign: "KD9XYZ", latitude: 0, longitude: 0, kind: "weather", comment: "", heard: .now,
                  distanceText: "3.8 mi", distanceMeters: 6100, bearing: 200, speedText: nil, canMessage: false),
            .init(callsign: "N9DIG", latitude: 0, longitude: 0, kind: "station", comment: "", heard: .now,
                  distanceText: "7.5 mi", distanceMeters: 12000, bearing: 300, speedText: nil, canMessage: true),
        ]
        s.conversations = [
            .init(peer: "W9ABC-9", unread: 1, messages: [
                .init(id: 1, outgoing: false, body: "See you at the hamfest, 73", time: .now.addingTimeInterval(-600), status: ""),
            ]),
        ]
        return s
    }
}
