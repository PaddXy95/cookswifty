import Fluent
import Foundation
import Vapor

/// What a recipe is made of when it is created or changed (from the form, an import or the API).
struct RecipeInput: Sendable, Equatable {
    var title: String
    var description: String? = nil
    var servings: String? = nil
    var prepMinutes: Int? = nil
    var cookMinutes: Int? = nil
    var totalMinutes: Int? = nil
    var sourceURL: String? = nil
    var ingredients: [RecipeItem] = []
    var instructions: [RecipeItem] = []
}

/// Sort orders of the recipe list.
enum RecipeSort: String, CaseIterable, Sendable {
    case newest, title, rating
}

/// A recipe as the list shows it.
struct RecipeSummary: Sendable, Equatable {
    let id: UUID
    let title: String
    let imageFile: String?
    /// The viewer's own stars; every person sees only their own rating.
    let myStars: Int?
    let createdAt: Date
    /// Total time, or preparation plus cooking when no total is given.
    var minutes: Int? = nil
    var servings: String? = nil
}

/// A recipe as its page shows it, for web and API.
struct RecipeDetail: Sendable {
    let recipe: Recipe
    let creator: User?
    let myStars: Int?
    let comments: [CommentView]
    let canDelete: Bool
}

/// The rules of the shared collection: validation, search, sorting, random pick and who may delete.
struct RecipeService {
    let db: any Database
    let texts: Texts

    static let maxTitle = 200
    static let maxDescription = 5_000
    static let maxServings = 100
    static let maxSource = 2_000
    static let maxMinutes = 10_080
    static let maxItems = 500
    static let maxItemLength = 1_000

    /// Creates a recipe.
    /// - Parameters:
    ///   - input: The input (validated here).
    ///   - user: The creator.
    ///   - imageFile: The stored image's file name, if any.
    /// - Returns: The saved recipe.
    /// - Throws: 422 for invalid input, database errors.
    func create(_ input: RecipeInput, by user: User, imageFile: String?) async throws -> Recipe {
        let valid = try Self.validate(input, texts: texts)
        let recipe = Recipe()
        recipe.apply(valid)
        recipe.imageFile = imageFile
        recipe.$createdBy.id = try user.requireID()
        recipe.createdAt = .now
        try await recipe.create(on: db)
        return recipe
    }

    /// Changes a recipe's content (everybody may edit; the image is handled by the caller).
    /// - Parameters:
    ///   - id: The recipe.
    ///   - input: The input (validated here).
    /// - Returns: The saved recipe.
    /// - Throws: 404, 422, database errors.
    func update(_ id: UUID, with input: RecipeInput) async throws -> Recipe {
        let valid = try Self.validate(input, texts: texts)
        let recipe = try await find(id)
        recipe.apply(valid)
        try await recipe.save(on: db)
        return recipe
    }

    /// A recipe by ID.
    /// - Parameter id: The recipe.
    /// - Returns: The recipe.
    /// - Throws: 404 when it does not exist.
    func find(_ id: UUID) async throws -> Recipe {
        guard let recipe = try await Recipe.find(id, on: db) else { throw Abort(.notFound) }
        return recipe
    }

    /// Deletes a recipe (creator or admin only); its ratings go with it.
    /// - Parameters:
    ///   - id: The recipe.
    ///   - user: Who deletes it.
    /// - Returns: The image file the caller must remove, if any.
    /// - Throws: 403 for anyone else, 404, database errors.
    func delete(_ id: UUID, by user: User) async throws -> String? {
        let recipe = try await find(id)
        guard Self.canDelete(recipe, by: user) else { throw Abort(.forbidden) }
        let image = recipe.imageFile
        try await recipe.delete(on: db)
        return image
    }

    /// The recipes matching a search, sorted, with the viewer's own stars.
    /// - Parameters:
    ///   - query: Text searched in title and ingredients, case-insensitively (umlauts too); empty or nil for all.
    ///   - sort: The order; `rating` sorts by the viewer's own stars.
    ///   - userID: The viewer.
    /// - Returns: The summaries.
    /// - Throws: Database errors.
    func list(query: String?, sort: RecipeSort, for userID: UUID) async throws -> [RecipeSummary] {
        let recipes = try await matching(query)
        var mine: [UUID: Int] = [:]
        for rating in try await RecipeRating.query(on: db).filter(\.$user.$id == userID).filter(\.$stars != nil).all() {
            mine[rating.$recipe.id] = rating.stars
        }
        let summaries = recipes.compactMap { recipe -> (RecipeSummary, String)? in
            guard let id = recipe.id else { return nil }
            return (RecipeSummary(id: id, title: recipe.title, imageFile: recipe.imageFile, myStars: mine[id],
                                  createdAt: recipe.createdAt, minutes: recipe.displayMinutes, servings: recipe.servings), recipe.titleKey)
        }
        let sorted: [(RecipeSummary, String)] = switch sort {
        case .newest: summaries.sorted { $0.0.createdAt > $1.0.createdAt }
        case .title: summaries.sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }
        case .rating: summaries.sorted { lhs, rhs in
            switch (lhs.0.myStars, rhs.0.myStars) {
            case let (l?, r?) where l != r: return l > r
            case (.some, nil): return true
            case (nil, .some): return false
            default: return lhs.1.localizedStandardCompare(rhs.1) == .orderedAscending
            }
        }
        }
        return sorted.map(\.0)
    }

    /// Everything a recipe page shows to a viewer.
    /// - Throws: 404, database errors.
    func detail(_ id: UUID, viewer: User) async throws -> RecipeDetail {
        let recipe = try await find(id)
        let creator: User? = if let creatorID = recipe.$createdBy.id { try await User.find(creatorID, on: db) } else { nil }
        let viewerID = try viewer.requireID()
        return RecipeDetail(recipe: recipe, creator: creator,
                            myStars: try await RatingService(db: db, texts: texts).stars(recipeID: id, userID: viewerID),
                            comments: try await CommentService(db: db, texts: texts).list(recipeID: id),
                            canDelete: Self.canDelete(recipe, by: viewer))
    }

    /// The key of a recipe's public link, created on first use (16 random bytes, base64url, 22 characters).
    /// - Throws: 404, database errors.
    func share(_ id: UUID) async throws -> String {
        let recipe = try await find(id)
        if let token = recipe.shareToken { return token }
        var generator = SystemRandomNumberGenerator()
        let token = base64URL(Data((0..<16).map { _ in UInt8.random(in: .min ... .max, using: &generator) }))
        // Only sets a key when none is there, so two people sharing at once get the same link.
        try await Recipe.query(on: db).filter(\.$id == id).filter(\.$shareToken == nil).set(\.$shareToken, to: token).update()
        guard let stored = try await Recipe.find(id, on: db)?.shareToken else { throw Abort(.notFound) }
        return stored
    }

    /// Ends a recipe's public link.
    /// - Throws: 404, database errors.
    func unshare(_ id: UUID) async throws {
        let recipe = try await find(id)
        recipe.shareToken = nil
        try await recipe.save(on: db)
    }

    /// The recipe behind a public link.
    /// - Throws: 404 for a malformed, unknown or ended key.
    func shared(token: String) async throws -> Recipe {
        guard token.count == 22, token.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }),
              let recipe = try await Recipe.query(on: db).filter(\.$shareToken == token).first() else { throw Abort(.notFound) }
        return recipe
    }

    /// Whether someone may delete a recipe: its creator or an admin.
    static func canDelete(_ recipe: Recipe, by user: User) -> Bool {
        user.isAdmin || recipe.$createdBy.id == user.id
    }

    /// A random recipe among the search results.
    /// - Parameters:
    ///   - query: The search, as in `list`.
    ///   - excluding: A recipe to skip (the current one), unless it is the only match.
    /// - Returns: The ID, or nil without matches.
    /// - Throws: Database errors.
    func randomID(query: String?, excluding: UUID?) async throws -> UUID? {
        var ids = try await matching(query).compactMap(\.id)
        if let excluding, ids.count > 1 { ids.removeAll { $0 == excluding } }
        return ids.randomElement()
    }

    /// Recipes whose search text contains the lower-cased query (filtered in Swift, so umlauts and `%`/`_` need no
    /// SQL handling).
    private func matching(_ query: String?) async throws -> [Recipe] {
        let all = try await Recipe.query(on: db).all()
        guard let term = query?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !term.isEmpty else { return all }
        return all.filter { $0.searchText.contains(term) }
    }

    /// The source as a web address: http(s) with a host, else nil (the source is plain text such as „Omas Kochbuch“).
    /// - Parameter source: The stored source.
    /// - Returns: The address to link to, or nil.
    static func webAddress(_ source: String?) -> URL? {
        guard let source, let url = URL(string: source), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              url.host?.isEmpty == false else { return nil }
        return url
    }

    /// A source is a web address (http or https) or plain text; anything that looks like another kind of address
    /// (`ftp://…`, `javascript:…`, `data:…`) is refused.
    static func isAllowedSource(_ source: String) -> Bool {
        if source.range(of: #"^[A-Za-z][A-Za-z0-9+.-]*://"#, options: .regularExpression) != nil {
            // Browsers read `\` as `/`, Foundation does not: `http://evil\@good` would show one host and open another.
            let unsafe = source.unicodeScalars.contains { $0 == "\\" || $0.properties.isWhitespace || $0.properties.generalCategory == .control }
            return !unsafe && webAddress(source) != nil
        }
        let lower = source.lowercased()
        return !["javascript:", "data:", "vbscript:", "file:"].contains { lower.hasPrefix($0) }
    }

    /// Trims the input, turns empty strings into nil, drops empty items and enforces the limits.
    /// - Parameters:
    ///   - input: The raw input.
    ///   - texts: For the error messages.
    /// - Returns: The cleaned input.
    /// - Throws: `Abort(.unprocessableEntity)` with the first problem.
    static func validate(_ input: RecipeInput, texts: Texts) throws -> RecipeInput {
        func clean(_ value: String?) -> String? {
            guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
            return trimmed
        }
        func fail(_ message: String) -> Abort { Abort(.unprocessableEntity, reason: message) }
        func items(_ list: [RecipeItem]) throws -> [RecipeItem] {
            let cleaned = list.compactMap { item in clean(item.text).map { RecipeItem(text: $0, isHeading: item.isHeading) } }
            guard cleaned.count <= maxItems else { throw fail(texts.tooManyItems) }
            guard cleaned.allSatisfy({ $0.text.count <= maxItemLength }) else { throw fail(texts.itemTooLong) }
            return cleaned
        }
        // A title is one line: control characters (line breaks, escapes) become spaces.
        let oneLine = String(String.UnicodeScalarView(input.title.unicodeScalars.map { $0.properties.generalCategory == .control ? " " : $0 }))
        guard let title = clean(oneLine) else { throw fail(texts.titleRequired) }
        guard title.count <= maxTitle else { throw fail(texts.titleTooLong) }
        var output = RecipeInput(title: title)
        output.description = clean(input.description)
        guard (output.description?.count ?? 0) <= maxDescription else { throw fail(texts.descriptionTooLong) }
        output.servings = clean(input.servings)
        guard (output.servings?.count ?? 0) <= maxServings else { throw fail(texts.servingsTooLong) }
        for minutes in [input.prepMinutes, input.cookMinutes, input.totalMinutes] {
            if let minutes, !(0...maxMinutes).contains(minutes) { throw fail(texts.minutesInvalid) }
        }
        output.prepMinutes = input.prepMinutes
        output.cookMinutes = input.cookMinutes
        output.totalMinutes = input.totalMinutes
        if let source = clean(input.sourceURL) {
            guard source.count <= maxSource, Self.isAllowedSource(source) else { throw fail(texts.sourceInvalid) }
            output.sourceURL = source
        }
        output.ingredients = try items(input.ingredients)
        output.instructions = try items(input.instructions)
        return output
    }
}

/// A person's own stars (1–5) per recipe; nobody sees anyone else's.
struct RatingService {
    let db: any Database
    let texts: Texts

    /// Sets the person's stars; nil removes the rating.
    /// - Parameters:
    ///   - recipeID: The recipe.
    ///   - user: The person.
    ///   - stars: 1–5 or nil.
    /// - Throws: 422 for other values, 404 for an unknown recipe.
    func set(recipeID: UUID, user: User, stars: Int?) async throws {
        if let stars, !(1...5).contains(stars) { throw Abort(.unprocessableEntity, reason: texts.starsInvalid) }
        guard try await Recipe.find(recipeID, on: db) != nil else { throw Abort(.notFound) }
        let userID = try user.requireID()
        let existing = try await RecipeRating.query(on: db).filter(\.$recipe.$id == recipeID).filter(\.$user.$id == userID).first()
        guard let stars else {
            try await existing?.delete(on: db)
            return
        }
        let rating = existing ?? RecipeRating()
        rating.$recipe.id = recipeID
        rating.$user.id = userID
        rating.stars = stars
        try await rating.save(on: db)
    }

    /// The person's stars for a recipe.
    /// - Parameters:
    ///   - recipeID: The recipe.
    ///   - userID: The person.
    /// - Returns: 1–5, or nil when not rated.
    /// - Throws: Database errors.
    func stars(recipeID: UUID, userID: UUID) async throws -> Int? {
        try await RecipeRating.query(on: db).filter(\.$recipe.$id == recipeID).filter(\.$user.$id == userID).first()?.stars
    }
}

extension String {
    /// nil for an empty string.
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

extension Request {
    /// Recipe rules for this request.
    var recipes: RecipeService { RecipeService(db: db, texts: texts) }
    /// Rating rules for this request.
    var ratings: RatingService { RatingService(db: db, texts: texts) }
}
