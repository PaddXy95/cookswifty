import Foundation

/// The amount at the start of an ingredient line („500 g Mehl“, „1,5 kg“, „1/2 TL“, „½“, „1 1/2“, „2-3“), so the
/// recipe page can scale it when the servings change. Lines without a leading amount are never scaled.
struct Quantity: Sendable, Equatable {
    /// The amount (the lower end of a range).
    let low: Double
    /// The upper end of a range („2-3“), if any.
    let high: Double?
    /// The amount as written.
    let text: String
    /// The rest of the line after the amount, with its leading space.
    let rest: String

    private static let unicodeFractions: [Character: Double] = ["½": 0.5, "¼": 0.25, "¾": 0.75, "⅓": 1.0 / 3, "⅔": 2.0 / 3, "⅛": 0.125]
    private static let amount = #"\d+\s+\d+/\d+|\d+/\d+|\d+(?:[.,]\d+)?(?:\s*[½¼¾⅓⅔⅛])?|[½¼¾⅓⅔⅛]"#
    private static let pattern = try! NSRegularExpression(
        pattern: #"^(\#(amount))(?:\s*(?:-|–|bis)\s*(\#(amount)))?(?![\d/.,])"#)
    private static let firstNumber = try! NSRegularExpression(pattern: #"\d+(?:[.,]\d+)?"#)

    /// The leading amount of an ingredient line.
    /// - Parameter line: The ingredient.
    /// - Returns: The amount and the rest, or nil when the line does not start with an amount.
    static func parse(_ line: String) -> Quantity? {
        let ns = line as NSString
        guard let match = pattern.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
              let low = value(ns.substring(with: match.range(at: 1))) else { return nil }
        let high = match.range(at: 2).location == NSNotFound ? nil : value(ns.substring(with: match.range(at: 2)))
        return Quantity(low: low, high: high, text: ns.substring(with: match.range), rest: ns.substring(from: match.range.upperBound))
    }

    /// The number of servings a recipe is written for: the first number in its servings text („20 Stück“ → 20).
    /// - Parameter servings: The servings text.
    /// - Returns: The number, or nil when there is none or it is 0.
    static func baseServings(_ servings: String) -> Double? {
        let ns = servings as NSString
        guard let match = firstNumber.firstMatch(in: servings, range: NSRange(location: 0, length: ns.length)),
              let value = Double(ns.substring(with: match.range).replacingOccurrences(of: ",", with: ".")), value > 0 else { return nil }
        return value
    }

    /// The value of one amount as written.
    private static func value(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        var total = 0.0
        var rest = Substring(trimmed)
        if let last = rest.last, let fraction = unicodeFractions[last] {
            total += fraction
            rest = rest.dropLast()
        }
        let parts = rest.split(separator: " ", omittingEmptySubsequences: true)
        for part in parts {
            if part.contains("/") {
                let pieces = part.split(separator: "/")
                guard pieces.count == 2, let a = Double(pieces[0]), let b = Double(pieces[1]), b != 0 else { return nil }
                total += a / b
            } else {
                guard let number = Double(part.replacingOccurrences(of: ",", with: ".")) else { return nil }
                total += number
            }
        }
        return total > 0 ? total : nil
    }

    /// A value for a `data-` attribute: `500`, `1.5`.
    static func attribute(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }
}
