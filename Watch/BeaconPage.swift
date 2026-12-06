import SwiftUI

struct BeaconPage: View {
    @EnvironmentObject var store: WatchStore

    var body: some View {
        if let snapshot = store.snapshot {
            TimelineView(.periodic(from: .now, by: 5)) { context in
                List {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(snapshot.callsign.isEmpty ? "No callsign" : snapshot.callsign).font(.headline)
                        Label(snapshot.connection, systemImage: "circle.fill")
                            .font(.footnote)
                            .foregroundStyle(snapshot.connection == "Verified" || snapshot.connection == "Receiving" ? .green : .orange)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(WatchSnapshot.beaconText(snapshot.beaconState))
                        if let last = snapshot.lastBeacon {
                            Text("Last: \(ageText(last, now: context.date))").font(.footnote).foregroundStyle(.secondary)
                        }
                        if let next = snapshot.nextBeacon, next > context.date {
                            Text("Next: \(next.formatted(date: .omitted, time: .shortened))")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    if store.beaconBusy {
                        Button(role: .cancel) {
                            store.stopBeacon()
                        } label: {
                            Label("Stop trying", systemImage: "xmark.circle")
                        }
                    } else {
                        Button {
                            store.beaconNow()
                        } label: {
                            Label("Beacon now", systemImage: "dot.radiowaves.left.and.right")
                        }
                    }
                    if let status = store.beaconStatus {
                        HStack(spacing: 6) {
                            if store.beaconBusy { ProgressView().frame(width: 16, height: 16) }
                            Text(status).font(.footnote)
                                .foregroundStyle(store.beaconOK == true ? .green : store.beaconOK == false ? .red : .secondary)
                        }
                    }
                    if let note = store.note {
                        Text(note).font(.footnote).foregroundStyle(.secondary)
                    }
                    Text("Updated \(ageText(snapshot.sent, now: context.date))")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Beacon")
        } else {
            WaitingForPhone()
        }
    }
}
