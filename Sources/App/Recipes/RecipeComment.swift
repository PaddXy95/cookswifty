import Fluent
import Foundation
import Vapor

/// A dated comment on a recipe; a person can write as many as they like (e.g. one each time they cook it).
final class RecipeComment: Model, @unchecked Sendable {
    static let schema = "recipe_comments"

    @ID(key: .id) var id: UUID?
    @Parent(key: "recipe_id") var recipe: Recipe
    @Parent(key: "user_id") var user: User
    @Field(key: "text") var text: String
    @Field(key: "created_at") var createdAt: Date

    init() {}
}

/// Creates `recipe_comments` and moves the single comments kept so far on ratings into it.
struct CreateRecipeComments: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(RecipeComment.schema)
            .id()
            .field("recipe_id", .uuid, .required, .references(Recipe.schema, "id", onDelete: .cascade))
            .field("user_id", .uuid, .required, .references(User.schema, "id", onDelete: .cascade))
            .field("text", .string, .required)
            .field("created_at", .datetime, .required)
            .create()
        for rating in try await RecipeRating.query(on: database).filter(\.$comment != nil).all() {
            guard let text = rating.comment else { continue }
            let comment = RecipeComment()
            comment.$recipe.id = rating.$recipe.id
            comment.$user.id = rating.$user.id
            comment.text = text
            comment.createdAt = rating.updatedAt ?? .now
            try await comment.create(on: database)
            rating.comment = nil
            if rating.stars == nil {
                try await rating.delete(on: database)
            } else {
                try await rating.save(on: database)
            }
        }
    }

    func revert(on database: any Database) async throws {
        try await database.schema(RecipeComment.schema).delete()
    }
}

/// A comment as the recipe page shows it.
struct CommentView: Sendable, Equatable {
    let id: UUID
    let userID: UUID
    let displayName: String
    let text: String
    let createdAt: Date
}

/// Dated comments: everyone sees all of them with name and date; the author or an admin may delete one.
struct CommentService {
    let db: any Database
    let texts: Texts

    static let maxLength = 5_000

    /// Adds a comment.
    /// - Parameters:
    ///   - recipeID: The recipe.
    ///   - user: The author.
    ///   - text: The text (trimmed).
    ///   - now: The time stamp.
    /// - Throws: 422 for an empty or too long text, 404 for an unknown recipe.
    @discardableResult
    func add(recipeID: UUID, user: User, text: String, now: Date) async throws -> CommentView {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw Abort(.unprocessableEntity, reason: texts.commentRequired) }
        guard text.count <= Self.maxLength else { throw Abort(.unprocessableEntity, reason: texts.commentTooLong) }
        guard try await Recipe.find(recipeID, on: db) != nil else { throw Abort(.notFound) }
        let comment = RecipeComment()
        comment.$recipe.id = recipeID
        comment.$user.id = try user.requireID()
        comment.text = text
        comment.createdAt = now
        try await comment.create(on: db)
        return CommentView(id: try comment.requireID(), userID: try user.requireID(), displayName: user.displayName, text: text,
                           createdAt: now)
    }

    /// Deletes a comment.
    /// - Parameters:
    ///   - id: The comment.
    ///   - user: Who deletes it.
    /// - Throws: 404, 403 for anyone but the author or an admin.
    func delete(_ id: UUID, by user: User) async throws {
        guard let comment = try await RecipeComment.find(id, on: db) else { throw Abort(.notFound) }
        guard user.isAdmin || comment.$user.id == user.id else { throw Abort(.forbidden) }
        try await comment.delete(on: db)
    }

    /// All comments of a recipe, newest first.
    /// - Parameter recipeID: The recipe.
    /// - Returns: The comments with their authors' names.
    /// - Throws: Database errors.
    func list(recipeID: UUID) async throws -> [CommentView] {
        try await RecipeComment.query(on: db).filter(\.$recipe.$id == recipeID).with(\.$user).sort(\.$createdAt, .descending).all()
            .compactMap { comment in
                guard let id = comment.id else { return nil }
                return CommentView(id: id, userID: comment.$user.id, displayName: comment.user.displayName, text: comment.text,
                                   createdAt: comment.createdAt)
            }
    }
}

extension Request {
    /// Comment rules for this request.
    var comments: CommentService { CommentService(db: db, texts: texts) }
}
