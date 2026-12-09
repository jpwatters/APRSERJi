import XCTest

final class StationStartupTests: XCTestCase {
    func testForegroundRestoresGPSAccordingToOperatorChoiceAndBeaconSource() {
        XCTAssertTrue(StationStartup.shouldResumeGPS(manualGPS: true, gpsBeaconing: false, touring: false))
        XCTAssertFalse(StationStartup.shouldResumeGPS(manualGPS: false, gpsBeaconing: false, touring: false))
        XCTAssertTrue(StationStartup.shouldResumeGPS(manualGPS: false, gpsBeaconing: true, touring: false))
        XCTAssertFalse(StationStartup.shouldResumeGPS(manualGPS: true, gpsBeaconing: false, touring: true))
    }
    func testAutomaticLoginHonorsDisconnectAndRunsOnce() {
        XCTAssertTrue(StationStartup.shouldAttemptLogin(autoConnect: true, checked: false, touring: false, disconnected: false))
        XCTAssertFalse(StationStartup.shouldAttemptLogin(autoConnect: true, checked: false, touring: false, disconnected: true))
        XCTAssertFalse(StationStartup.shouldAttemptLogin(autoConnect: true, checked: true, touring: false, disconnected: false))
        XCTAssertFalse(StationStartup.shouldAttemptLogin(autoConnect: false, checked: false, touring: false, disconnected: false))
    }
}
