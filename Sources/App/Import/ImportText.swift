import Foundation

/// Reads durations and text from imported recipe data (schema.org and Mealie), which comes in many shapes.
enum ImportText {
    private static let iso = try! NSRegularExpression(pattern: #"^P(?:(\d+(?:\.\d+)?)D)?(?:T(?:(\d+(?:\.\d+)?)H)?(?:(\d+(?:\.\d+)?)M)?(?:(\d+(?:\.\d+)?)S)?)?$"#,
                                                     options: .caseInsensitive)
    private static let freeHours = try! NSRegularExpression(pattern: #"(\d+(?:[.,]\d+)?)\s*(?:stunden|stunde|std\.?|hours|hour|hrs|hr|h)\b"#,
                                                           options: .caseInsensitive)
    private static let freeMinutes = try! NSRegularExpression(pattern: #"(\d+(?:[.,]\d+)?)\s*(?:minuten|minute|min\.?|minutes|mins|m)\b"#,
                                                             options: .caseInsensitive)

    /// Minutes from a duration in any of the usual shapes: ISO 8601, a bare number (minutes), free text in German or
    /// English, `{minValue}`, or an array (the first readable entry). Zero or unreadable gives nil.
    /// - Parameter value: The raw value.
    /// - Returns: Whole minutes (seconds round up), or nil.
    static func minutes(_ value: Any?) -> Int? {
        switch value {
        case let number as Int: return number > 0 ? number : nil
        case let number as Double: return number > 0 ? Int(number.rounded()) : nil
        case let array as [Any]: return array.lazy.compactMap { minutes($0) }.first
        case let object as [String: Any]: return minutes(object["minValue"] ?? object["value"])
        case let text as String: return minutes(text: text.trimmingCharacters(in: .whitespacesAndNewlines))
        default: return nil
        }
    }

    private static func minutes(text: String) -> Int? {
        // Real durations are short; a cap keeps the patterns below from slow scans of hostile input.
        guard !text.isEmpty, text.count <= 100 else { return nil }
        if let number = Int(text) { return number > 0 ? number : nil }
        let ns = text as NSString
        if let match = iso.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) {
            func part(_ i: Int) -> Double {
                let range = match.range(at: i)
                return range.location == NSNotFound ? 0 : Double(ns.substring(with: range)) ?? 0
            }
            let total = part(1) * 1_440 + part(2) * 60 + part(3) + part(4) / 60
            return total > 0 ? Int(total.rounded(.up)) : nil
        }
        func sum(_ regex: NSRegularExpression) -> Double {
            regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).reduce(0) { total, match in
                total + (Double(ns.substring(with: match.range(at: 1)).replacingOccurrences(of: ",", with: ".")) ?? 0)
            }
        }
        let total = sum(freeHours) * 60 + sum(freeMinutes)
        return total > 0 ? Int(total.rounded()) : nil
    }

    /// Plain text from HTML: tags removed, `<br>` and block ends become line breaks, entities decoded, spaces collapsed
    /// per line, at most one empty line in a row, trimmed.
    /// - Parameter html: The text.
    /// - Returns: The plain text.
    static func plain(_ html: String) -> String {
        var text = stripTags(html)
        text = decodeEntities(text)
        let lines = text.components(separatedBy: .newlines).map {
            $0.replacingOccurrences(of: #"[ \t\x{00A0}]+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        }
        var result: [String] = []
        for line in lines where !(line.isEmpty && (result.last?.isEmpty ?? true)) {
            result.append(line)
        }
        while result.last?.isEmpty == true { result.removeLast() }
        return result.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Removes tags in one pass (linear, also for hostile input such as millions of `<`): `<br>` and the ends of `p`,
    /// `div`, `li` and `h1`–`h6` become line breaks, other tags vanish, a `<` without a later `>` stays as text.
    static func stripTags(_ html: String) -> String {
        let scalars = Array(html.unicodeScalars)
        var output = String.UnicodeScalarView()
        var index = 0
        while index < scalars.count {
            guard scalars[index] == "<" else {
                output.append(scalars[index])
                index += 1
                continue
            }
            guard let end = scalars[(index + 1)...].firstIndex(of: ">") else {
                output.append(contentsOf: scalars[index...])
                break
            }
            if isLineBreakTag(String(String.UnicodeScalarView(scalars[(index + 1)..<end]))) { output.append("\n") }
            index = end + 1
        }
        return String(output)
    }

    private static func isLineBreakTag(_ inner: String) -> Bool {
        let tag = inner.lowercased().filter { !$0.isWhitespace }
        if tag == "br" || tag == "br/" { return true }
        return ["/p", "/div", "/li", "/h1", "/h2", "/h3", "/h4", "/h5", "/h6"].contains(tag)
    }

    /// Strings from a string (split at line breaks), an array, or objects with `textValue`, `text` or `name`; empty
    /// entries are dropped and each entry is turned into plain text.
    /// - Parameter value: The raw value.
    /// - Returns: The entries.
    static func strings(_ value: Any?) -> [String] {
        switch value {
        case let text as String:
            return plain(text).components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        case let array as [Any]:
            return array.flatMap { strings($0) }
        case let object as [String: Any]:
            return strings(object["textValue"] ?? object["text"] ?? object["name"])
        default:
            return []
        }
    }

    private static let named: [String: String] = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}",
                                                 "ndash": "–", "mdash": "—", "hellip": "…", "auml": "ä", "ouml": "ö", "uuml": "ü",
                                                 "Auml": "Ä", "Ouml": "Ö", "Uuml": "Ü", "szlig": "ß", "deg": "°", "frac12": "½",
                                                 "frac14": "¼", "frac34": "¾", "eacute": "é", "egrave": "è"]

    private static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let regex = try! NSRegularExpression(pattern: #"&(#x[0-9a-fA-F]+|#\d+|[a-zA-Z]+[0-9]*);"#)
        let ns = text as NSString
        var result = ""
        var last = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            result += ns.substring(with: NSRange(location: last, length: match.range.location - last))
            let name = ns.substring(with: match.range(at: 1))
            var replacement: String?
            if name.hasPrefix("#x"), let code = UInt32(name.dropFirst(2), radix: 16), let scalar = Unicode.Scalar(code) {
                replacement = String(Character(scalar))
            } else if name.hasPrefix("#"), let code = UInt32(name.dropFirst()), let scalar = Unicode.Scalar(code) {
                replacement = String(Character(scalar))
            } else {
                replacement = named[name]
            }
            result += replacement ?? ns.substring(with: match.range)
            last = match.range.upperBound
        }
        result += ns.substring(from: last)
        return result
    }
}
