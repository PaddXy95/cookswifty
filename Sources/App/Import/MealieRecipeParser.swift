import Foundation

/// Reads one recipe of a Mealie export (spec „Abbildung Mealie → Rezept“); field names in camelCase (API, JSON editor)
/// or snake_case (export files).
enum MealieRecipeParser {
    /// Whether a JSON object is a Mealie recipe: a `slug` and a list of ingredient objects.
    static func isMealie(_ object: [String: Any]) -> Bool {
        guard object["slug"] is String else { return false }
        return (object["recipeIngredient"] ?? object["recipe_ingredient"]) is [Any]
    }

    /// The recipe; nil without a title.
    static func recipe(from object: [String: Any]) -> ImportedRecipe? {
        func value(_ camel: String) -> Any? {
            if let found = object[camel], !(found is NSNull) { return found }
            let snake = camel.replacingOccurrences(of: "URL", with: "Url")
                .replacingOccurrences(of: #"([a-z0-9])([A-Z])"#, with: "$1_$2", options: .regularExpression).lowercased()
            if let found = object[snake], !(found is NSNull) { return found }
            return nil
        }
        let title = ImportText.plain(value("name") as? String ?? "")
        guard !title.isEmpty else { return nil }
        var notes: [ImportNote] = []

        var description = (value("description") as? String).map(ImportText.plain) ?? ""
        for note in value("notes") as? [[String: Any]] ?? [] {
            let text = ImportText.plain(note["text"] as? String ?? "")
            guard !text.isEmpty else { continue }
            let noteTitle = ImportText.plain(note["title"] as? String ?? "")
            description += (description.isEmpty ? "" : "\n\n") + (noteTitle.isEmpty ? text : "\(noteTitle): \(text)")
        }

        func minutes(seconds: String, text: [String]) -> Int? {
            if let seconds = (value(seconds) as? NSNumber)?.doubleValue, seconds > 0 { return Int((seconds / 60).rounded(.up)) }
            for key in text {
                guard let raw = value(key) as? String, !raw.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
                if let minutes = ImportText.minutes(raw) { return minutes }
                if !notes.contains(.timeUnreadable) { notes.append(.timeUnreadable) }
                return nil
            }
            return nil
        }

        var ingredients: [RecipeItem] = []
        for item in value("recipeIngredient") as? [Any] ?? [] {
            if let text = item as? String {
                let plain = ImportText.plain(text)
                if !plain.isEmpty { ingredients.append(RecipeItem(text: plain, isHeading: false)) }
                continue
            }
            guard let ingredient = item as? [String: Any] else { continue }
            func field(_ camel: String, _ snake: String) -> Any? {
                let found = ingredient[camel] ?? ingredient[snake]
                return found is NSNull ? nil : found
            }
            if let heading = (field("title", "title") as? String).map(ImportText.plain), !heading.isEmpty {
                ingredients.append(RecipeItem(text: heading, isHeading: true))
            }
            let display = ImportText.plain(field("display", "display") as? String ?? "")
            let original = ImportText.plain(field("originalText", "original_text") as? String ?? "")
            var text = !display.isEmpty ? display : original
            if text.isEmpty {
                var parts: [String] = []
                if let quantity = (field("quantity", "quantity") as? NSNumber)?.doubleValue, quantity > 0 { parts.append(format(quantity)) }
                if let unit = (field("unit", "unit") as? [String: Any])?["name"] as? String, !unit.isEmpty { parts.append(unit) }
                if let food = (field("food", "food") as? [String: Any])?["name"] as? String, !food.isEmpty { parts.append(food) }
                if let note = field("note", "note") as? String, !note.trimmingCharacters(in: .whitespaces).isEmpty { parts.append(note) }
                text = ImportText.plain(parts.joined(separator: " "))
            }
            if !text.isEmpty { ingredients.append(RecipeItem(text: text, isHeading: false)) }
        }

        var instructions: [RecipeItem] = []
        for step in value("recipeInstructions") as? [[String: Any]] ?? [] {
            if let heading = (step["title"] as? String).map(ImportText.plain), !heading.isEmpty {
                instructions.append(RecipeItem(text: heading, isHeading: true))
            }
            let text = ImportText.plain(step["text"] as? String ?? "")
            if !text.isEmpty { instructions.append(RecipeItem(text: text, isHeading: false)) }
        }

        var servings = ImportText.plain(value("recipeYield") as? String ?? "")
        if servings.isEmpty, let count = (value("recipeServings") as? NSNumber)?.doubleValue, count > 0 { servings = format(count) }

        var input = RecipeInput(title: title, description: description.isEmpty ? nil : description,
                                servings: servings.isEmpty ? nil : servings, sourceURL: value("orgURL") as? String,
                                ingredients: ingredients, instructions: instructions)
        input.prepMinutes = minutes(seconds: "prepTimeSeconds", text: ["prepTime"])
        input.cookMinutes = minutes(seconds: "performTimeSeconds", text: ["performTime", "cookTime"])
        input.totalMinutes = minutes(seconds: "totalTimeSeconds", text: ["totalTime"])

        var stars: Int?
        if let rating = (value("rating") as? NSNumber)?.doubleValue, rating > 0 { stars = min(5, max(1, Int(rating.rounded()))) }

        let comments = (value("comments") as? [[String: Any]] ?? []).compactMap { comment -> ImportedComment? in
            let text = ImportText.plain(comment["text"] as? String ?? "")
            guard !text.isEmpty else { return nil }
            let user = comment["user"] as? [String: Any]
            return ImportedComment(username: user?["username"] as? String, text: text,
                                   createdAt: date(comment["createdAt"] ?? comment["created_at"]))
        }
        let hasImage = !((value("image") as? String)?.trimmingCharacters(in: .whitespaces).isEmpty ?? true)
        return ImportedRecipe(input: input, expectsImage: hasImage, createdAt: date(value("createdAt")) ?? date(value("dateAdded")), stars: stars,
                              comments: comments, notes: notes)
    }

    /// `400` for 400.0, `0,5` for 0.5.
    static func format(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value).replacingOccurrences(of: ".", with: ",")
    }

    /// A date from Mealie's ISO strings, with or without time zone and fraction, or a plain date.
    static func date(_ value: Any?) -> Date? {
        guard let text = value as? String, !text.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        for options: ISO8601DateFormatter.Options in [[.withInternetDateTime, .withFractionalSeconds], [.withInternetDateTime]] {
            iso.formatOptions = options
            if let date = iso.date(from: text) { return date }
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        for format in ["yyyy-MM-dd'T'HH:mm:ss.SSSSSS", "yyyy-MM-dd'T'HH:mm:ss.SSS", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }
}
