import Foundation
import WatchConnectivity

/** The Watch end of the link to APRSERJi on the iPhone: holds the latest snapshot and sends commands back. */
@MainActor
final class WatchStore: NSObject, ObservableObject {
    @Published private(set) var snapshot: WatchSnapshot?
    @Published private(set) var phoneReachable = false
    /** A short note after a command, e.g. "Message queued". */
    @Published var note: String?
    /** Where the last Beacon now stands: "Getting your position", "Waking APRSERJi on your iPhone", the result. */
    @Published private(set) var beaconStatus: String?
    @Published private(set) var beaconOK: Bool?
    /** True while a Beacon now is still trying to reach the iPhone or waiting for its answer. */
    @Published private(set) var beaconBusy = false

    private var beaconId: String?
    /** When the iPhone said it had the current request. */
    private var beaconAccepted: Date?
    private var beaconTask: Task<Void, Never>?
    private lazy var locator = WatchLocator()

    private let session: WCSession? = WCSession.isSupported() ? .default : nil

    override init() {
        super.init()
        if WatchTour.enabled {
            // Screenshot tour: demo data, no iPhone needed.
            snapshot = WatchTour.demo
            phoneReachable = true
            return
        }
        session?.delegate = self
        session?.activate()
    }

    func send(_ command: WatchCommand, note: String? = nil) {
        guard !WatchTour.enabled, let session else { return }
        if session.activationState == .activated && session.isReachable {
            session.sendMessage(command.dictionary, replyHandler: nil) { [weak self] _ in
                // Not delivered right away; queue it so the iPhone gets it later.
                session.transferUserInfo(command.dictionary)
                Task { @MainActor in self?.note = "Will send when your iPhone is in reach" }
            }
        } else {
            session.transferUserInfo(command.dictionary)
        }
        if let note { self.note = note }
    }

    func refresh() { send(.refresh) }

    /**
     Beacon now. Sends the request with the Watch's position, which wakes APRSERJi on the iPhone in the
     background even when it isn't open. Keeps trying every 10 seconds for 5 minutes until the iPhone answers
     whether the beacon went out.
     */
    func beaconNow() {
        guard !WatchTour.enabled, let session else { return }
        beaconTask?.cancel()
        beaconBusy = true
        beaconOK = nil
        beaconStatus = "Getting your position"
        beaconTask = Task { [weak self] in
            guard let self else { return }
            let fix = await self.locator.fix()
            var request = BeaconRequest()
            if let fix {
                request.latitude = fix.coordinate.latitude
                request.longitude = fix.coordinate.longitude
                request.accuracy = fix.horizontalAccuracy
                request.time = fix.timestamp
            }
            self.beaconId = request.id
            let message = WatchCommand.beaconNow(request).dictionary
            let started = Date()
            self.beaconAccepted = nil
            var attempts = 0
            var lastTry = Date.distantPast
            while !Task.isCancelled, self.beaconId == request.id, Date().timeIntervalSince(started) < 300 {
                // Ask again every 10 seconds until the iPhone takes it, and again if it took it but
                // hasn't answered in 45 seconds (it may have been stopped in the background).
                let due = self.beaconAccepted.map { Date().timeIntervalSince($0) > 45 } ?? (Date().timeIntervalSince(lastTry) >= 10)
                if due, session.activationState == .activated {
                    attempts += 1
                    lastTry = Date()
                    self.beaconAccepted = nil
                    self.beaconStatus = attempts == 1 ? "Waking APRSERJi on your iPhone"
                        : "Still trying to reach your iPhone (try \(attempts))"
                    session.sendMessage(message, replyHandler: { [weak self] reply in
                        guard reply["accepted"] != nil else { return }
                        Task { @MainActor in
                            guard let self else { return }
                            guard self.beaconId == request.id, self.beaconBusy else { return }
                            self.beaconAccepted = Date()
                            self.beaconStatus = "iPhone is sending the beacon"
                        }
                    }, errorHandler: nil)
                }
                try? await Task.sleep(for: .seconds(1))
            }
            guard !Task.isCancelled, self.beaconId == request.id, self.beaconBusy else { return }
            self.finishBeacon(ok: false, "Couldn't reach APRSERJi on your iPhone. Open it there and try again.")
        }
    }

    /** Stops trying; a beacon the iPhone already started may still go out. */
    func stopBeacon() {
        beaconTask?.cancel()
        beaconTask = nil
        beaconId = nil
        beaconBusy = false
        beaconOK = nil
        beaconStatus = "Stopped"
    }

    private func finishBeacon(ok: Bool, _ text: String) {
        beaconTask?.cancel()
        beaconTask = nil
        beaconId = nil
        beaconBusy = false
        beaconOK = ok
        beaconStatus = text
    }

    fileprivate func receive(_ dictionary: [String: Any]) {
        guard let result = BeaconResult(dictionary), result.id == beaconId else { return }
        finishBeacon(ok: result.ok, result.detail)
        refresh()
    }

    fileprivate func apply(_ context: [String: Any]) {
        if let value = WatchSnapshot(context) { snapshot = value }
    }

    fileprivate func setReachable(_ reachable: Bool) { phoneReachable = reachable }
}

extension WatchStore: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        let context = session.receivedApplicationContext
        let reachable = session.isReachable
        Task { @MainActor in
            self.apply(context)
            self.setReachable(reachable)
            self.refresh()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in self.apply(applicationContext) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        Task { @MainActor in self.receive(message) }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        Task { @MainActor in self.receive(userInfo) }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in self.setReachable(reachable) }
    }
}
