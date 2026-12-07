import Foundation
import TOMLKit
import XCTest

final class PortableSettingsTests: XCTestCase {
    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let name = "PortableSettingsTests-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    func testDesktopRoundTripPreservesExtensionsAndDesktopEntries() throws {
        try withDefaults { defaults in
            let windows = """
            ["aprs"]
            "callsign" = "N0ABC-9"
            "server" = "rotate.aprs2.net"
            "port" = 14581
            "passcode" = "12345"
            "connect_on_startup" = false
            "radius_km" = 145

            [["aprs"."servers"]]
            "name" = "Regional"
            "host" = "example.invalid"
            "port" = 14580

            ["map"]
            "latitude" = 44.5
            "longitude" = -93.5
            "tile_url" = "https://tiles.example.invalid/{z}/{x}/{y}"

            ["display"]
            "units" = "metric"
            "cleared_before_millis" = 1700000000000

            [["ports"]]
            "name" = "GPS"
            "transport" = "serial"
            "device" = 'COM88'

            ["extensions"."literal.key"]
            "date" = 2026-12-06
            "time" = 10:20:00
            "stamp" = 2026-12-06T10:20:00-05:00
            "numbers" = [1, 2.5, inf, nan]
            """
            let imported = try PortableSettings.load(windows)
            XCTAssertEqual(imported.passcode, "12345")
            XCTAssertFalse(imported.template.contains("12345"))
            imported.apply(to: defaults)
            XCTAssertEqual(defaults.string(forKey: "callsign"), "N0ABC-9")
            XCTAssertEqual(defaults.string(forKey: "port"), "14581")
            XCTAssertEqual(defaults.string(forKey: "tilePreset"), "Custom")
            XCTAssertEqual(defaults.string(forKey: "customTileURL"), "https://tiles.example.invalid/{z}/{x}/{y}")
            XCTAssertTrue(defaults.bool(forKey: "useMetric"))
            XCTAssertTrue(defaults.bool(forKey: "aprsISDeliberatelyDisconnected"))
            defaults.set("rotate.example.invalid", forKey: "server")
            let result = try TOMLTable(string: PortableSettings.export(from: defaults))
            XCTAssertEqual(result["aprs"]?["server"]?.string, "rotate.example.invalid")
            XCTAssertEqual(result["aprs"]?["radius_km"]?.int, 145)
            XCTAssertEqual(result["aprs"]?["passcode"]?.string, "-1")
            XCTAssertEqual(result["display"]?["cleared_before_millis"]?.int, 1700000000000)
            XCTAssertEqual(result["map"]?["tile_url"]?.string, "https://tiles.example.invalid/{z}/{x}/{y}")
            XCTAssertEqual(result["ports"]?[0]?["device"]?.string, "COM88")
            XCTAssertEqual(result["aprs"]?["servers"]?[0]?["name"]?.string, "Regional")
            let extensionTable = result["extensions"]?["literal.key"]?.table
            XCTAssertEqual(extensionTable?["date"]?.date?.day, 6)
            XCTAssertEqual(extensionTable?["stamp"]?.dateTime?.offset?.offset, -300)
            XCTAssertEqual(extensionTable?["time"]?.time?.second, 0)
            XCTAssertTrue(extensionTable?["numbers"]?[3]?.double?.isNaN == true)
        }
    }

    func testAppleExportIsImportableWithExplicitPasscode() throws {
        try withDefaults { defaults in
            defaults.set("N0ABC", forKey: "callsign")
            defaults.set("14582", forKey: "port")
            defaults.set(false, forKey: "layerTracks")
            defaults.set(38.2, forKey: "mapLatitude")
            defaults.set(true, forKey: "useMetric")
            defaults.set("44.12", forKey: "beaconLatitude")
            defaults.set("-72.8", forKey: "beaconLongitude")
            defaults.set("315", forKey: "fixedAltitudeMeters")
            defaults.set("Fixed position", forKey: "beaconSource")
            let exported = try PortableSettings.export(from: defaults, passcode: "12345")
            let saved = try PortableSettings.storedCredential(in: exported)
            XCTAssertEqual(saved.callsign, "N0ABC")
            XCTAssertEqual(saved.passcode, "12345")
            let imported = try PortableSettings.load(exported)
            XCTAssertEqual(imported.passcode, "12345")
            XCTAssertEqual(imported.values["mapLatitude"] as? Double, 38.2)
            XCTAssertEqual(imported.values["layerTracks"] as? Bool, false)
            XCTAssertEqual(imported.values["beaconSource"] as? String, "Fixed position")
            XCTAssertEqual(Double(imported.values["fixedAltitudeMeters"] as? String ?? ""), 315)
        }
    }

    func testWindowsRadiusCanOverrideAppleExtension() throws {
        let imported = try PortableSettings.load("""
            [aprs]
            radius_km = 120
            [display]
            restore_stations = false
            [aprserji]
            range_center_miles = 500
            restore_station_minutes = 60
            """)
        XCTAssertEqual(imported.values["rangeCenterMiles"] as? Int, 75)
        XCTAssertEqual(imported.values["restoreStationMinutes"] as? Int, 0)
    }

    func testAppleAndDesktopShareCompatibleBeaconAndTrackSettings() throws {
        try withDefaults { defaults in
            let imported = try PortableSettings.load("""
                [beacon]
                smart = true
                minimum_seconds = 20
                maximum_seconds = 600
                smart_slow_knots = 5
                comments = ["First", "Second"]
                selected_comment = 1
                [logging]
                csv = false
                gpx = true
                calls = ["N0ABC-9"]
                [weather]
                radar_enabled = true
                radar_opacity = 0.6
                """)
            imported.apply(to: defaults)
            XCTAssertEqual(defaults.string(forKey: "beaconMode"), "SmartBeaconing")
            XCTAssertEqual(defaults.string(forKey: "beaconComment"), "Second")
            XCTAssertEqual(defaults.integer(forKey: "smartMinSeconds"), 20)
            XCTAssertEqual(defaults.integer(forKey: "smartSlowSeconds"), 600)
            XCTAssertTrue(defaults.bool(forKey: "trackLogGPX"))
            XCTAssertFalse(defaults.bool(forKey: "trackLogCSV"))
            let output = try TOMLTable(string: PortableSettings.export(from: defaults))
            XCTAssertEqual(output["beacon"]?["comments"]?[0]?.string, "First")
            XCTAssertEqual(output["beacon"]?["comments"]?[1]?.string, "Second")
            XCTAssertEqual(output["logging"]?["calls"]?[0]?.string, "N0ABC-9")
        }
    }

    func testRejectsMalformedFilesAndInvalidSharedValuesBeforeApplying() throws {
        for text in [
            "[aprs\npasscode = 'private'",
            "[aprs]\nport = 65536",
            "[aprs]\ncallsign = 'invalid!",
            "[aprs]\npasscode = 'private'",
            "[map]\nlatitude = nan",
            "[display]\nunits = 'other'",
            "[display]\ntrails = 1",
            "[groups]\nnames = [1]"
        ] {
            XCTAssertThrowsError(try PortableSettings.load(text)) { error in
                XCTAssertFalse(error.localizedDescription.contains("private"))
            }
        }
    }
}
