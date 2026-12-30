import Foundation
import XCTest

final class AppleIntegrationTests: XCTestCase {
    func testSearchUsesWholeValueForWildcardsAndSubstringForPlainText() {
        XCTAssertTrue(SearchPattern(" kc9* ").matches("KC9KKO-9"))
        XCTAssertFalse(SearchPattern("KC9*").matches("XKC9KKO"))
        XCTAssertTrue(SearchPattern("*-?").matches("KJ4DXK-9"))
        XCTAssertFalse(SearchPattern("*-?").matches("KJ4DXK-10"))
        XCTAssertTrue(SearchPattern("a.b*").matches("A.B-1"))
        XCTAssertFalse(SearchPattern("a.b*").matches("AXB-1"))
        XCTAssertTrue(SearchPattern("kenwood").matches("My Kenwood radio"))
        XCTAssertTrue(SearchPattern("").matches(""))
    }

    func testMailAndMessageDraftsPreserveRecipientAndBody() throws {
        let mail = try XCTUnwrap(ComposeURL.mail(to: "field+ops@example.org", subject: "Radio & GPS", body: "Copy? 73 + 1"))
        let parts = try XCTUnwrap(URLComponents(url: mail, resolvingAgainstBaseURL: false))
        XCTAssertEqual(parts.scheme, "mailto")
        XCTAssertEqual(parts.path, "field+ops@example.org")
        XCTAssertEqual(parts.queryItems, [URLQueryItem(name: "subject", value: "Radio & GPS"), URLQueryItem(name: "body", value: "Copy? 73 + 1")])
        XCTAssertEqual(ComposeURL.messages(to: "+15555550123", body: "A&B")?.absoluteString, "sms:%2B15555550123&body=A%26B")
    }

    func testQRZReplyWithAndWithoutPublishedEmail() {
        let entry = QRZFields.parse(Data("<QRZDatabase><Callsign><call>W1TEST</call><name>A &amp; B</name><email>field@example.org</email></Callsign></QRZDatabase>".utf8))
        XCTAssertEqual(entry["call"], "W1TEST")
        XCTAssertEqual(entry["name"], "A & B")
        XCTAssertEqual(entry["email"], "field@example.org")
        let noEmail = QRZFields.parse(Data("<QRZDatabase><Callsign><call>W1TEST</call></Callsign></QRZDatabase>".utf8))
        XCTAssertNil(noEmail["email"])
        let expired = QRZFields.parse(Data("<QRZDatabase><Session><Error>Session Timeout</Error></Session></QRZDatabase>".utf8))
        XCTAssertEqual(expired["Error"], "Session Timeout")
    }
}
