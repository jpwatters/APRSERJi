import Foundation

/** Flattens QRZ.com's XML reply into element name → text (the last one wins; the reply has no repeats we use). */
final class QRZFields: NSObject, XMLParserDelegate {
    private var fields: [String: String] = [:]
    private var text = ""

    static func parse(_ data: Data) -> [String: String] {
        let reader = QRZFields()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        return reader.fields
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { fields[elementName] = value }
        text = ""
    }
}
