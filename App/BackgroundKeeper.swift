#if os(iOS)
import CoreLocation
import UIKit

/**
 * Keeps APRSERJi running on iPhone and iPad after it leaves the screen, so the APRS-IS connection, beaconing and
 * message notifications carry on. iOS suspends an app within seconds of going to the background unless it is
 * receiving location updates with the location background mode, so while either switch is on this runs a
 * low-power location stream (about 3 km accuracy; the blue location indicator shows while it runs in the
 * background) and lets the GPS tracker keep running too.
 *
 *  - Run in background: keep running when you switch to another app.
 *  - Keep running when locked: keep running when the screen locks.
 *
 * Locking is told apart from switching apps by the device's data protection: with a passcode set, protected data
 * becomes unavailable within about ten seconds of locking. Without a passcode the lock can't be seen, and the
 * app counts as unlocked.
 */
@MainActor
final class BackgroundKeeper: NSObject, CLLocationManagerDelegate {
    static let shared = BackgroundKeeper()
    static let backgroundKey = "runInBackground"
    static let lockedKey = "keepRunningWhenLocked"

    /** The GPS tracker, allowed to run in the background while this keeps the app running. */
    weak var gps: GPSTracker?
    private let manager = CLLocationManager()
    private(set) var running = false
    private var inBackground = false
    private var lockCheck: Task<Void, Never>?

    private var runInBackground: Bool { UserDefaults.standard.bool(forKey: Self.backgroundKey) }
    private var keepWhenLocked: Bool { UserDefaults.standard.bool(forKey: Self.lockedKey) }

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        manager.distanceFilter = 500
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = true
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(locked),
                           name: UIApplication.protectedDataWillBecomeUnavailableNotification, object: nil)
        center.addObserver(self, selector: #selector(unlocked),
                           name: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil)
    }

    /**
     * Starts or stops to match the switches while the app is on screen. Location updates have to start while the
     * app is in front for iOS to let them continue in the background with "While Using the App" permission.
     */
    func settingsChanged() {
        guard !inBackground else { return }
        if runInBackground || keepWhenLocked { start() } else { stop() }
    }

    func becameActive() {
        inBackground = false
        lockCheck?.cancel()
        settingsChanged()
    }

    /** The app left the screen. Returns true when it keeps running (GPS included). */
    @discardableResult
    func enteredBackground() -> Bool {
        inBackground = true
        guard running, runInBackground || keepWhenLocked else {
            stop()
            return false
        }
        lockCheck?.cancel()
        if !runInBackground {
            // Only "when locked": if the data protection hasn't gone away by now, this was a switch to another app.
            lockCheck = Task { [weak self] in
                try? await Task.sleep(for: .seconds(15))
                guard let self, !Task.isCancelled, self.inBackground,
                      UIApplication.shared.isProtectedDataAvailable else { return }
                self.stop()
            }
        }
        return true
    }

    @objc private func locked() {
        lockCheck?.cancel()
        if inBackground && !keepWhenLocked { stop() }
    }

    @objc private func unlocked() {
        if inBackground && !runInBackground { stop() }
    }

    private func start() {
        guard !running else { return }
        let status = manager.authorizationStatus
        guard status == .authorizedWhenInUse || status == .authorizedAlways else {
            if status == .notDetermined { manager.requestWhenInUseAuthorization() }
            return
        }
        manager.allowsBackgroundLocationUpdates = true
        manager.startUpdatingLocation()
        gps?.allowBackground(true)
        running = true
    }

    private func stop() {
        lockCheck?.cancel()
        if running {
            manager.stopUpdatingLocation()
            manager.allowsBackgroundLocationUpdates = false
            running = false
        }
        gps?.allowBackground(false)
        // Off screen and no longer kept running: GPS stops too, so iOS can suspend the app (it starts again on return).
        if inBackground { gps?.stop() }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.settingsChanged() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {}
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
#endif
