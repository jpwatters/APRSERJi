import Foundation

/**
 What a search field matches. Plain text matches anywhere, ignoring case. With * (any run of characters) or
 ? (one character) the whole value must match: KC9* starts with KC9, *-9 ends in -9, Yaesu FT?D, *Kenwood*.
 */
struct SearchPattern {
    private let text: String
    private let regex: NSRegularExpression?

    init(_ query: String) {
        text = query.trimmingCharacters(in: .whitespaces)
        if text.contains("*") || text.contains("?") {
            let body = text.map { ch -> String in
                switch ch {
                case "*": return ".*"
                case "?": return "."
                default: return NSRegularExpression.escapedPattern(for: String(ch))
                }
            }.joined()
            regex = try? NSRegularExpression(pattern: "^" + body + "$", options: [.caseInsensitive])
        } else {
            regex = nil
        }
    }

    var isEmpty: Bool { text.isEmpty }

    func matches(_ value: String) -> Bool {
        if text.isEmpty { return true }
        if let regex {
            return regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil
        }
        return value.localizedCaseInsensitiveContains(text)
    }
}
