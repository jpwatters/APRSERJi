import XCTest
import CryptoKit
import AppKit

final class SharedAprsArtworkTests: XCTestCase {
    func testEverySymbolLoadsFromTheCoreBundleAndMatchesTheManifest() throws {
        let bundle = Bundle(for: Self.self)
        let manifestURL = try XCTUnwrap(bundle.url(forResource: "manifest", withExtension: "json", subdirectory: "aprs-symbols"))
        let manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any])
        let symbols = try XCTUnwrap(manifest["symbols"] as? [String: [String: String]])
        XCTAssertEqual(symbols.count, 188)
        for (table, directory) in [("/", "primary"), ("\\", "alternate")] {
            for code in 33...126 {
                let symbol = String(UnicodeScalar(code)!)
                let name = try XCTUnwrap(SharedAprsArtwork.identifier(table: table, symbol: symbol))
                let image = try XCTUnwrap(SharedAprsArtwork.image(named: name, bundle: bundle), name)
                XCTAssertEqual(image.size, NSSize(width: 32, height: 32))
                XCTAssertFalse(image.isTemplate)
                let hex = String(code, radix: 16)
                let url = try XCTUnwrap(bundle.url(forResource: hex, withExtension: "png", subdirectory: "aprs-symbols/png/" + directory))
                let hash = SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
                XCTAssertEqual(hash, symbols["\(directory)/\(hex).svg"]?["png_sha256"], name)
            }
        }
    }

    func testWeatherEarthquakeAndOverlaysStayDistinct() throws {
        let bundle = Bundle(for: Self.self)
        func image(_ table: String, _ symbol: String) throws -> Data {
            let name = try XCTUnwrap(SharedAprsArtwork.identifier(table: table, symbol: symbol))
            let result = try XCTUnwrap(SharedAprsArtwork.image(named: name, bundle: bundle))
            return try XCTUnwrap(result.tiffRepresentation)
        }
        XCTAssertNotEqual(try image("/", "_"), try image("\\", "Q"))
        XCTAssertNotEqual(try image("2", "_"), try image("\\", "_"))
        XCTAssertNil(SharedAprsArtwork.identifier(table: "../", symbol: "_"))
        XCTAssertNil(SharedAprsArtwork.identifier(table: "/", symbol: "🚀"))
        XCTAssertNil(SharedAprsArtwork.image(named: "aprs|primary|../5f|", bundle: bundle))
    }
}
