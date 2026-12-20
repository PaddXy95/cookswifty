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
    let averageStars: Double?
    let ratingCount: Int
    let createdAt: Date
    /// Total time, or preparation plus cooking when no total is given.
    var minutes: Int? = nil
    var servings: String? = nil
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
        guard user.isAdmin || recipe.$createdBy.id == user.id else { throw Abort(.forbidden) }
        let image = recipe.imageFile
        try await recipe.delete(on: db)
        return image
    }

    /// The recipes matching a search, sorted.
    /// - Parameters:
    ///   - query: Text searched in title and ingredients, case-insensitively (umlauts too); empty or nil for all.
    ///   - sort: The order.
    /// - Returns: The summaries.
    /// - Throws: Database errors.
    func list(query: String?, sort: RecipeSort) async throws -> [RecipeSummary] {
        let recipes = try await matching(query)
        var stats: [UUID: (sum: Int, count: Int)] = [:]
        for rating in try await RecipeRating.query(on: db).filter(\.$stars != nil).all() {
            guard let stars = rating.stars else { continue }
            stats[rating.$recipe.id, default: (0, 0)].sum += stars
            stats[rating.$recipe.id, default: (0, 0)].count += 1
        }
        let summaries = recipes.compactMap { recipe -> (RecipeSummary, String)? in
            guard let id = recipe.id else { return nil }
            let stat = stats[id]
            return (RecipeSummary(id: id, title: recipe.title, imageFile: recipe.imageFile,
                                  averageStars: stat.map { Double($0.sum) / Double($0.count) }, ratingCount: stat?.count ?? 0,
                                  createdAt: recipe.createdAt, minutes: recipe.displayMinutes, servings: recipe.servings), recipe.titleKey)
        }
        let sorted: [(RecipeSummary, String)] = switch sort {
        case .newest: summaries.sorted { $0.0.createdAt > $1.0.createdAt }
        case .title: summaries.sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }
        case .rating: summaries.sorted { lhs, rhs in
            switch (lhs.0.averageStars, rhs.0.averageStars) {
            case let (l?, r?) where l != r: return l > r
            case (.some, nil): return true
            case (nil, .some): return false
            default: return lhs.1.localizedStandardCompare(rhs.1) == .orderedAscending
            }
        }
        }
        return sorted.map(\.0)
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
        guard let title = clean(input.title) else { throw fail(texts.titleRequired) }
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
            guard source.count <= maxSource, let url = URL(string: source), let scheme = url.scheme?.lowercased(),
                  ["http", "https"].contains(scheme), url.host?.isEmpty == false else { throw fail(texts.sourceInvalid) }
            output.sourceURL = source
        }
        output.ingredients = try items(input.ingredients)
        output.instructions = try items(input.instructions)
        return output
    }
}

/// A rating as the recipe page shows it.
struct RatingView: Sendable, Equatable {
    let userID: UUID
    let displayName: String
    let stars: Int?
    let comment: String?
    let updatedAt: Date?
}

/// Per-person stars and comments.
struct RatingService {
    let db: any Database
    let texts: Texts

    static let maxComment = 5_000

    /// Sets a person's rating; both empty deletes it.
    /// - Parameters:
    ///   - recipeID: The recipe.
    ///   - user: The person.
    ///   - stars: 1–5 or nil.
    ///   - comment: The comment (trimmed; empty is nil).
    /// - Throws: 422 for invalid stars or a too long comment, 404 for an unknown recipe.
    func set(recipeID: UUID, user: User, stars: Int?, comment: String?) async throws {
        if let stars, !(1...5).contains(stars) { throw Abort(.unprocessableEntity, reason: texts.starsInvalid) }
        let comment = comment?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        if let comment, comment.count > Self.maxComment { throw Abort(.unprocessableEntity, reason: texts.commentTooLong) }
        guard try await Recipe.find(recipeID, on: db) != nil else { throw Abort(.notFound) }
        let userID = try user.requireID()
        let existing = try await RecipeRating.query(on: db).filter(\.$recipe.$id == recipeID).filter(\.$user.$id == userID).first()
        if stars == nil && comment == nil {
            try await existing?.delete(on: db)
            return
        }
        let rating = existing ?? RecipeRating()
        rating.$recipe.id = recipeID
        rating.$user.id = userID
        rating.stars = stars
        rating.comment = comment
        try await rating.save(on: db)
    }

    /// All ratings of a recipe, newest first.
    /// - Parameter recipeID: The recipe.
    /// - Returns: The ratings with the people's names.
    /// - Throws: Database errors.
    func ratings(for recipeID: UUID) async throws -> [RatingView] {
        try await RecipeRating.query(on: db).filter(\.$recipe.$id == recipeID).with(\.$user).all()
            .map { RatingView(userID: $0.$user.id, displayName: $0.user.displayName, stars: $0.stars, comment: $0.comment,
                              updatedAt: $0.updatedAt) }
            .sorted { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }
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
