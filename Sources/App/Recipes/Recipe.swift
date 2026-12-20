import Fluent
import SQLKit
import Foundation

/// A recipe of the shared collection (spec „Datenmodell“).
final class Recipe: Model, @unchecked Sendable {
    static let schema = "recipes"

    @ID(key: .id) var id: UUID?
    @Field(key: "title") var title: String
    @OptionalField(key: "description") var descriptionText: String?
    @Field(key: "ingredients") var ingredients: [RecipeItem]
    @Field(key: "instructions") var instructions: [RecipeItem]
    @OptionalField(key: "servings") var servings: String?
    @OptionalField(key: "prep_minutes") var prepMinutes: Int?
    @OptionalField(key: "cook_minutes") var cookMinutes: Int?
    @OptionalField(key: "total_minutes") var totalMinutes: Int?
    @OptionalField(key: "source_url") var sourceURL: String?
    /// Key of the public read-only link `/s/<key>`; nil while the recipe is not shared.
    @OptionalField(key: "share_token") var shareToken: String?
    @OptionalField(key: "image_file") var imageFile: String?
    @OptionalParent(key: "created_by") var createdBy: User?
    /// Lower-cased title and ingredient texts, searched with `contains`.
    @Field(key: "search_text") var searchText: String
    /// Lower-cased title for sorting.
    @Field(key: "title_key") var titleKey: String
    @Field(key: "created_at") var createdAt: Date
    @Timestamp(key: "updated_at", on: .update) var updatedAt: Date?

    init() {}

    /// Total time, or preparation plus cooking when no total is given; nil without times.
    var displayMinutes: Int? {
        if let totalMinutes { return totalMinutes }
        guard prepMinutes != nil || cookMinutes != nil else { return nil }
        return (prepMinutes ?? 0) + (cookMinutes ?? 0)
    }

    /// Copies validated input into the stored fields, including the derived search and sort keys.
    /// - Parameter input: Validated input.
    func apply(_ input: RecipeInput) {
        title = input.title
        descriptionText = input.description
        ingredients = input.ingredients
        instructions = input.instructions
        servings = input.servings
        prepMinutes = input.prepMinutes
        cookMinutes = input.cookMinutes
        totalMinutes = input.totalMinutes
        sourceURL = input.sourceURL
        titleKey = input.title.lowercased()
        searchText = ([input.title] + input.ingredients.map(\.text)).joined(separator: "\n").lowercased()
    }
}

/// A person's stars and comment on a recipe (spec: per person, both optional, one row per recipe and user).
final class RecipeRating: Model, @unchecked Sendable {
    static let schema = "recipe_ratings"

    @ID(key: .id) var id: UUID?
    @Parent(key: "recipe_id") var recipe: Recipe
    @Parent(key: "user_id") var user: User
    @OptionalField(key: "stars") var stars: Int?
    @OptionalField(key: "comment") var comment: String?
    @Timestamp(key: "updated_at", on: .update) var updatedAt: Date?

    init() {}
}

/// Creates `recipes` and `recipe_ratings`.
struct CreateRecipes: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(Recipe.schema)
            .id()
            .field("title", .string, .required)
            .field("description", .string)
            .field("ingredients", .json, .required)
            .field("instructions", .json, .required)
            .field("servings", .string)
            .field("prep_minutes", .int)
            .field("cook_minutes", .int)
            .field("total_minutes", .int)
            .field("source_url", .string)
            .field("image_file", .string)
            .field("created_by", .uuid, .references(User.schema, "id", onDelete: .setNull))
            .field("search_text", .string, .required)
            .field("title_key", .string, .required)
            .field("created_at", .datetime, .required)
            .field("updated_at", .datetime)
            .create()
        try await database.schema(RecipeRating.schema)
            .id()
            .field("recipe_id", .uuid, .required, .references(Recipe.schema, "id", onDelete: .cascade))
            .field("user_id", .uuid, .required, .references(User.schema, "id", onDelete: .cascade))
            .field("stars", .int)
            .field("comment", .string)
            .field("updated_at", .datetime)
            .unique(on: "recipe_id", "user_id")
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(RecipeRating.schema).delete()
        try await database.schema(Recipe.schema).delete()
    }
}

/// Adds `recipes.share_token` with a unique index (the key of a recipe's public link).
struct AddRecipeShareToken: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(Recipe.schema).field("share_token", .string).update()
        try await (database as! any SQLDatabase).raw("CREATE UNIQUE INDEX recipes_share_token ON recipes (share_token)").run()
    }

    func revert(on database: any Database) async throws {
        try await (database as! any SQLDatabase).raw("DROP INDEX recipes_share_token").run()
        try await database.schema(Recipe.schema).deleteField("share_token").update()
    }
}
