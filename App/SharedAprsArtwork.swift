import SwiftUI

#if os(macOS)
typealias AprsNativeImage = NSImage
#else
import UIKit
typealias AprsNativeImage = UIImage
#endif

/// APRS artwork is supplied by the pinned core; system images remain a UI fallback.
enum SharedAprsArtwork {
    private static let cache = NSCache<NSString, AprsNativeImage>()

    static func identifier(table: String, symbol: String) -> String? {
        guard table.count == 1, symbol.utf8.count == 1,
              let code = symbol.utf8.first, (33...126).contains(code) else { return nil }
        let overlay = table != "/" && table != "\\" ? table : ""
        guard overlay.isEmpty || overlay.range(of: "^[A-Z0-9]$", options: .regularExpression) != nil else { return nil }
        return "aprs|\(table == "/" ? "primary" : "alternate")|\(String(code, radix: 16))|\(overlay)"
    }

    static func image(named name: String, bundle: Bundle = .main) -> AprsNativeImage? {
        let key = (bundle.bundleURL.path + "|" + name) as NSString
        if let found = cache.object(forKey: key) { return found }
        let parts = name.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 4, parts[0] == "aprs", ["primary", "alternate"].contains(parts[1]),
              let code = UInt8(parts[2], radix: 16), (33...126).contains(code),
              parts[2] == String(code, radix: 16),
              parts[3].isEmpty || parts[3].range(of: "^[A-Z0-9]$", options: .regularExpression) != nil,
              let url = bundle.url(forResource: parts[2], withExtension: "png", subdirectory: "aprs-symbols/png/" + parts[1]),
              let base = AprsNativeImage(contentsOfFile: url.path) else { return nil }
        let overlay = parts[3]
        #if os(macOS)
        let result = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { bounds in
            base.draw(in: bounds)
            if !overlay.isEmpty {
                let text = NSAttributedString(string: overlay, attributes: [.font: NSFont.boldSystemFont(ofSize: 17), .foregroundColor: NSColor.black])
                let size = text.size()
                let rect = NSRect(x: (32 - size.width) / 2 - 1, y: 32 - size.height - 2, width: size.width + 2, height: size.height)
                NSColor.white.setFill(); NSBezierPath(rect: rect).fill()
                text.draw(at: NSPoint(x: rect.minX + 1, y: rect.minY))
            }
            return true
        }
        result.isTemplate = false
        #else
        let format = UIGraphicsImageRendererFormat(); format.scale = 3
        let result = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32), format: format).image { context in
            base.draw(in: CGRect(x: 0, y: 0, width: 32, height: 32))
            if !overlay.isEmpty {
                let text = NSAttributedString(string: overlay, attributes: [.font: UIFont.boldSystemFont(ofSize: 17), .foregroundColor: UIColor.black])
                let size = text.size()
                let rect = CGRect(x: (32 - size.width) / 2 - 1, y: 2, width: size.width + 2, height: size.height)
                UIColor.white.setFill(); context.fill(rect)
                text.draw(at: CGPoint(x: rect.minX + 1, y: rect.minY))
            }
        }.withRenderingMode(.alwaysOriginal)
        #endif
        cache.setObject(result, forKey: key)
        return result
    }
}

struct AprsSymbolImage: View {
    let name: String
    var body: some View {
        if let image = SharedAprsArtwork.image(named: name) {
            #if os(macOS)
            Image(nsImage: image).resizable().scaledToFit().frame(width: 24, height: 24)
            #else
            Image(uiImage: image).resizable().scaledToFit().frame(width: 24, height: 24)
            #endif
        } else {
            Image(systemName: name.hasPrefix("aprs|") ? "mappin" : name)
        }
    }
}
