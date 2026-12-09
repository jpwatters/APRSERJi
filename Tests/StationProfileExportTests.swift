import Foundation
import XCTest

final class StationProfileExportTests: XCTestCase {
    func testSavedProfileCanRestoreMessagingIntentWithoutSharingCredentials() throws {
        let data = StationProfileExport.xml(callsign: "N0ABC-9", host: "2001:db8::1", port: 14580,
                                            messaging: true, coordinates: (37.946, 23.770, nil))
        let xml = try XMLDocument(data: data)
        let root = try XCTUnwrap(xml.rootElement())
        XCTAssertEqual(root.name, "APRSISCE")
        XCTAssertEqual(root.elements(forName: "CallSign").first?.stringValue, "N0ABC-9")
        XCTAssertEqual(root.elements(forName: "Password").first?.stringValue, "-1")
        XCTAssertEqual(root.elements(forName: "APRSERJi.Messaging").first?.stringValue, "1")
        XCTAssertEqual(root.elements(forName: "APRSISPort").first?.stringValue, "[2001:db8::1]:14580")
        XCTAssertEqual(root.elements(forName: "Latitude").first?.stringValue.flatMap(Double.init), 37.946)
        XCTAssertTrue(root.elements(forName: "Altitude").isEmpty)
    }
}
