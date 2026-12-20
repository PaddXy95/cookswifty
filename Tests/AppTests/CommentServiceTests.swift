@testable import App
import Fluent
import Foundation
import Testing
import Vapor
import VaporTesting

@Suite("CommentService")
struct CommentServiceTests {
    func expectStatus(_ status: HTTPStatus, _ body: () async throws -> Void) async {
        do {
            try await body()
            Issue.record("expected \(status)")
        } catch let error as any AbortError {
            #expect(error.status == status)
        } catch {
            Issue.record("unexpected \(error)")
        }
    }

    @Test func severalCommentsNewestFirstWithDates() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app)
            let recipe = try await seedRecipe(app, title: "Brot", by: anna)
            let comments = CommentService(db: app.db, texts: .de)
            let monday = Date(timeIntervalSince1970: 1_800_000_000)
            try await comments.add(recipeID: recipe.requireID(), user: anna, text: "  Etwas zu salzig. ", now: monday)
            try await comments.add(recipeID: recipe.requireID(), user: anna, text: "Mit weniger Salz perfekt.", now: monday.addingTimeInterval(86_400))
            let list = try await comments.list(recipeID: recipe.requireID())
            #expect(list.map(\.text) == ["Mit weniger Salz perfekt.", "Etwas zu salzig."])
            #expect(list[1].createdAt == monday)
            #expect(list[0].displayName == "Anna")
        }
    }

    @Test func emptyOrTooLongRejected() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app)
            let recipe = try await seedRecipe(app, title: "Brot", by: anna)
            let comments = CommentService(db: app.db, texts: .de)
            await expectStatus(.unprocessableEntity) { try await comments.add(recipeID: recipe.requireID(), user: anna, text: "   ", now: .now) }
            await expectStatus(.unprocessableEntity) {
                try await comments.add(recipeID: recipe.requireID(), user: anna, text: String(repeating: "x", count: 5_001), now: .now)
            }
            await expectStatus(.notFound) { try await comments.add(recipeID: UUID(), user: anna, text: "x", now: .now) }
        }
    }

    @Test func deleteOnlyOwnOrByAdmin() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app, subject: "anna")
            let bea = try await createUser(app, subject: "bea", name: "Bea")
            let admin = try await createUser(app, subject: "admin", name: "Admin", isAdmin: true)
            let recipe = try await seedRecipe(app, title: "Brot", by: anna)
            let comments = CommentService(db: app.db, texts: .de)
            try await comments.add(recipeID: recipe.requireID(), user: anna, text: "eins", now: .now)
            try await comments.add(recipeID: recipe.requireID(), user: anna, text: "zwei", now: .now)
            let list = try await comments.list(recipeID: recipe.requireID())
            await expectStatus(.forbidden) { try await comments.delete(list[0].id, by: bea) }
            try await comments.delete(list[0].id, by: anna)
            try await comments.delete(list[1].id, by: admin)
            #expect(try await RecipeComment.query(on: app.db).count() == 0)
        }
    }

    @Test func commentsGoWithRecipeAndUser() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app, subject: "anna")
            let bea = try await createUser(app, subject: "bea", name: "Bea")
            let recipe = try await seedRecipe(app, title: "Brot", by: anna)
            let other = try await seedRecipe(app, title: "Dal", by: anna)
            let comments = CommentService(db: app.db, texts: .de)
            try await comments.add(recipeID: recipe.requireID(), user: anna, text: "a", now: .now)
            try await comments.add(recipeID: other.requireID(), user: bea, text: "b", now: .now)
            _ = try await RecipeService(db: app.db, texts: .de).delete(recipe.requireID(), by: anna)
            #expect(try await RecipeComment.query(on: app.db).count() == 1)
            try await bea.delete(on: app.db)
            #expect(try await RecipeComment.query(on: app.db).count() == 0)
        }
    }
}
