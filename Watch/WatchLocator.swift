import CoreLocation
import Foundation

/** One position fix from the Watch's own location, for Beacon now. Gives up after a few seconds. */
@MainActor
final class WatchLocator: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var waiting: CheckedContinuation<CLLocation?, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    /** A fix no older than two minutes, or nil after [seconds] if there's none (or no permission). */
    func fix(within seconds: Double = 8) async -> CLLocation? {
        if let last = manager.location, Date().timeIntervalSince(last.timestamp) < 60, (0...100).contains(last.horizontalAccuracy) {
            return last
        }
        switch manager.authorizationStatus {
        case .denied, .restricted: return nil
        case .notDetermined: manager.requestWhenInUseAuthorization()
        default: manager.requestLocation()
        }
        return await withCheckedContinuation { continuation in
            waiting = continuation
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(seconds))
                self?.finish(nil)
            }
        }
    }

    private func finish(_ location: CLLocation?) {
        guard let waiting else { return }
        self.waiting = nil
        waiting.resume(returning: location)
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let best = locations.last
        Task { @MainActor in
            if let best, Date().timeIntervalSince(best.timestamp) < 120, best.horizontalAccuracy >= 0 { self.finish(best) }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(nil) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            switch status {
            case .authorizedWhenInUse, .authorizedAlways: if self.waiting != nil { self.manager.requestLocation() }
            case .denied, .restricted: self.finish(nil)
            default: break
            }
        }
    }
}
