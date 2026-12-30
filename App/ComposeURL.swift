import Foundation

enum ComposeURL {
    static func messages(to: String, body bodyText: String) -> URL? {
        URL(string: "sms:\(Self.escape(to))&body=\(Self.escape(bodyText))")
    }

    static func mail(to: String, subject: String, body bodyText: String) -> URL? {
        URL(string: "mailto:\(Self.escape(to, keeping: "@"))?subject=\(Self.escape(subject))&body=\(Self.escape(bodyText))")
    }

    /** Percent-encodes everything but letters, digits and -._~ (and [keeping]), so &, ?, + and = stay literal. */
    private static func escape(_ text: String, keeping extra: String = "") -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~" + extra)
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }
}
