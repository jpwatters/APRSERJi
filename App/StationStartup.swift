import Foundation

enum StationStartup {
    static func shouldResumeGPS(manualGPS: Bool, gpsBeaconing: Bool, touring: Bool) -> Bool {
        gpsBeaconing || (manualGPS && !touring)
    }

    static func shouldAttemptLogin(autoConnect: Bool, checked: Bool, touring: Bool, disconnected: Bool) -> Bool {
        autoConnect && !checked && !touring && !disconnected
    }
}
