import Foundation

/// One ingredient or step; a heading starts a section (spec „Datenmodell“).
struct RecipeItem: Codable, Sendable, Equatable {
    var text: String
    var isHeading: Bool
}

/// Converts between the edit form's text fields and recipe items: a line starting with `#` is a heading; ingredients
/// are one per line, steps are blocks separated by blank lines.
enum RecipeText {
    /// Ingredients from text: every non-empty line is an item, `#` lines are headings.
    /// - Parameter text: The text field's content.
    /// - Returns: The items.
    static func ingredients(from text: String) -> [RecipeItem] {
        lines(text).compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return nil }
            return item(trimmed)
        }
    }

    /// Steps from text: blocks separated by blank lines; a `#` line is a heading of its own (also inside a block); the
    /// remaining lines of a block are one step, joined with newlines.
    /// - Parameter text: The text field's content.
    /// - Returns: The items.
    static func instructions(from text: String) -> [RecipeItem] {
        var items: [RecipeItem] = []
        var block: [String] = []
        func flush() {
            if !block.isEmpty { items.append(RecipeItem(text: block.joined(separator: "\n"), isHeading: false)) }
            block = []
        }
        for line in lines(text) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                flush()
            } else if trimmed.hasPrefix("#") {
                flush()
                items.append(item(trimmed))
            } else {
                block.append(trimmed)
            }
        }
        flush()
        return items
    }

    /// Ingredients as text for the edit form.
    static func text(ingredients: [RecipeItem]) -> String {
        ingredients.map { $0.isHeading ? "# \($0.text)" : $0.text }.joined(separator: "\n")
    }

    /// Steps as text for the edit form (blank line between items).
    static func text(instructions: [RecipeItem]) -> String {
        instructions.map { $0.isHeading ? "# \($0.text)" : $0.text }.joined(separator: "\n\n")
    }

    private static func lines(_ text: String) -> [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    private static func item(_ trimmed: String) -> RecipeItem {
        guard trimmed.hasPrefix("#") else { return RecipeItem(text: trimmed, isHeading: false) }
        return RecipeItem(text: String(trimmed.drop(while: { $0 == "#" })).trimmingCharacters(in: .whitespaces), isHeading: true)
    }
}
