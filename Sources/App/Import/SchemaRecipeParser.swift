import Foundation

/// Reads schema.org `Recipe` data: from the JSON-LD blocks of a web page or from a JSON file (spec „Abbildung
/// schema.org → Rezept“).
enum SchemaRecipeParser {

    /// All recipes in a page's JSON-LD blocks; broken blocks are skipped.
    /// - Parameters:
    ///   - html: The page.
    ///   - pageURL: The page's address (source and base for relative image addresses).
    /// - Returns: The recipes, in page order.
    static func recipes(inHTML html: String, pageURL: URL) -> [ImportedRecipe] {
        var roots: [Any] = []
        for json in jsonLDBlocks(in: html) {
            if let value = try? JSONSerialization.jsonObject(with: Data(json.utf8), options: [.fragmentsAllowed]) {
                roots.append(value)
            }
        }
        return recipes(in: roots, pageURL: pageURL)
    }

    /// The contents of `<script type="application/ld+json">` blocks, found by plain searches (linear, also for pages full
    /// of unclosed tags).
    static func jsonLDBlocks(in html: String) -> [String] {
        var blocks: [String] = []
        var position = html.startIndex
        while let open = html.range(of: "<script", options: .caseInsensitive, range: position..<html.endIndex) {
            guard let tagEnd = html[open.upperBound...].firstIndex(of: ">") else { break }
            let tag = html[open.upperBound..<tagEnd]
            let contentStart = html.index(after: tagEnd)
            guard let close = html.range(of: "</script", options: .caseInsensitive, range: contentStart..<html.endIndex) else { break }
            if tag.range(of: "application/ld+json", options: .caseInsensitive) != nil {
                blocks.append(String(html[contentStart..<close.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines))
            }
            position = close.upperBound
        }
        return blocks
    }

    /// All recipes in a JSON file (an object, an array or a `@graph`).
    /// - Parameters:
    ///   - data: The file.
    ///   - pageURL: The address it came from, if any.
    /// - Returns: The recipes.
    static func recipes(inJSON data: Data, pageURL: URL?) -> [ImportedRecipe] {
        guard let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return [] }
        return recipes(in: [value], pageURL: pageURL)
    }

    /// Whether a JSON object is a schema.org recipe (`@type` or `type`, a string or a list, any case).
    static func isRecipe(_ object: [String: Any]) -> Bool {
        let type = object["@type"] ?? object["type"]
        let types = (type as? [Any] ?? [type as Any]).compactMap { ($0 as? String)?.lowercased() }
        return types.contains("recipe") || types.contains("https://schema.org/recipe") || types.contains("http://schema.org/recipe")
    }

    static func recipes(in roots: [Any], pageURL: URL?) -> [ImportedRecipe] {
        parse(roots, pageURL: pageURL).recipes
    }

    /// The recipes, and how many recipe objects had no title.
    static func parse(_ roots: [Any], pageURL: URL?) -> (recipes: [ImportedRecipe], untitled: Int) {
        var nodes: [[String: Any]] = []
        func collect(_ value: Any) {
            if let array = value as? [Any] {
                array.forEach(collect)
            } else if let object = value as? [String: Any] {
                nodes.append(object)
                if let graph = object["@graph"] { collect(graph) }
            }
        }
        roots.forEach(collect)
        var byID: [String: [String: Any]] = [:]
        for node in nodes { if let id = node["@id"] as? String { byID[id] = node } }
        let recipeNodes = nodes.filter(isRecipe)
        let recipes = recipeNodes.compactMap { recipe(from: $0, byID: byID, pageURL: pageURL) }
        return (recipes, recipeNodes.count - recipes.count)
    }

    /// One recipe; nil without a title.
    static func recipe(from node: [String: Any], byID: [String: [String: Any]] = [:], pageURL: URL?) -> ImportedRecipe? {
        let title = ImportText.plain(node["name"] as? String ?? node["headline"] as? String ?? "")
        guard !title.isEmpty else { return nil }
        var notes: [ImportNote] = []
        func minutes(_ key: String) -> Int? {
            guard let raw = node[key], !(raw is NSNull), !((raw as? String)?.isEmpty ?? false) else { return nil }
            let value = ImportText.minutes(raw)
            if value == nil, !notes.contains(.timeUnreadable) { notes.append(.timeUnreadable) }
            return value
        }
        let description = (node["description"] as? String).map(ImportText.plain).flatMap { $0.isEmpty ? nil : $0 }
        let source = (node["url"] as? String).flatMap { URL(string: $0, relativeTo: pageURL)?.absoluteURL }
            .flatMap { ["http", "https"].contains($0.scheme?.lowercased() ?? "") ? $0.absoluteString : nil } ?? pageURL?.absoluteString
        var input = RecipeInput(title: title, description: description, servings: servings(node["recipeYield"] ?? node["yield"]),
                                sourceURL: source,
                                ingredients: ImportText.strings(node["recipeIngredient"] ?? node["ingredients"]).map { RecipeItem(text: $0, isHeading: false) },
                                instructions: steps(node["recipeInstructions"]))
        input.prepMinutes = minutes("prepTime")
        input.cookMinutes = minutes("cookTime")
        input.totalMinutes = minutes("totalTime")
        var seen = Set<String>()
        let images = imageURLs(node["image"], byID: byID, base: pageURL, seen: &seen)
        return ImportedRecipe(input: input, imageURLs: images, notes: notes)
    }

    /// Steps from a string, a list, `HowToStep`, `HowToSection` (its name becomes a heading) or an object with index keys.
    static func steps(_ value: Any?) -> [RecipeItem] {
        switch value {
        case let text as String:
            return ImportText.strings(text).map { RecipeItem(text: $0, isHeading: false) }
        case let array as [Any]:
            return array.flatMap(steps)
        case let object as [String: Any]:
            let type = ((object["@type"] ?? object["type"]) as? String)?.lowercased()
            if type == "howtosection" || object["itemListElement"] != nil || (object["item"] != nil && type != "howtostep") {
                var items: [RecipeItem] = []
                if let name = object["name"] as? String, !ImportText.plain(name).isEmpty {
                    items.append(RecipeItem(text: ImportText.plain(name), isHeading: true))
                }
                return items + steps(object["itemListElement"] ?? object["item"])
            }
            if let text = (object["text"] as? String) ?? (object["name"] as? String) {
                let plain = ImportText.plain(text)
                return plain.isEmpty ? [] : [RecipeItem(text: plain, isHeading: false)]
            }
            let indexed = object.keys.compactMap { key in Int(key).map { ($0, key) } }.sorted { $0.0 < $1.0 }
            if !indexed.isEmpty { return indexed.flatMap { steps(object[$0.1]) } }
            return []
        default:
            return []
        }
    }

    /// The longest text among the yield values („4 Portionen“ before „4“).
    static func servings(_ value: Any?) -> String? {
        let candidates: [String]
        switch value {
        case let text as String: candidates = [text]
        case let number as Int: candidates = [String(number)]
        case let number as Double: candidates = [number == number.rounded() ? String(Int(number)) : String(number)]
        case let array as [Any]: candidates = array.compactMap { servings($0) }
        default: candidates = []
        }
        return candidates.map { ImportText.plain($0) }.filter { !$0.isEmpty }.max { $0.count < $1.count }
    }

    static func imageURLs(_ value: Any?, byID: [String: [String: Any]], base: URL?, seen: inout Set<String>) -> [URL] {
        switch value {
        case let text as String:
            return URL(string: text, relativeTo: base).map { [$0.absoluteURL] } ?? []
        case let array as [Any]:
            var result: [URL] = []
            for item in array { result += imageURLs(item, byID: byID, base: base, seen: &seen) }
            return result
        case let object as [String: Any]:
            if let url = object["url"] ?? object["contentUrl"] { return imageURLs(url, byID: byID, base: base, seen: &seen) }
            if let id = object["@id"] as? String, !seen.contains(id), let target = byID[id] {
                seen.insert(id)
                return imageURLs(target, byID: byID, base: base, seen: &seen)
            }
            return []
        default:
            return []
        }
    }
}
