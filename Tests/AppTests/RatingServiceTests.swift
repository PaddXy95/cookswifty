@testable import App
import Fluent
import Foundation
import Testing
import Vapor
import VaporTesting

@Suite("RatingService")
struct RatingServiceTests {
    @Test func setAndReadOwnStars() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app)
            let recipe = try await seedRecipe(app, title: "Brot", by: anna)
            let ratings = RatingService(db: app.db, texts: .de)
            try await ratings.set(recipeID: recipe.requireID(), user: anna, stars: 4)
            #expect(try await ratings.stars(recipeID: recipe.requireID(), userID: anna.requireID()) == 4)
        }
    }

    @Test func starsOutOfRangeRejected() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app)
            let recipe = try await seedRecipe(app, title: "Brot", by: anna)
            let ratings = RatingService(db: app.db, texts: .de)
            for stars in [0, 6] {
                do {
                    try await ratings.set(recipeID: recipe.requireID(), user: anna, stars: stars)
                    Issue.record("expected 422")
                } catch let error as any AbortError {
                    #expect(error.status == .unprocessableEntity)
                }
            }
        }
    }

    @Test func nilStarsDeleteTheRating() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app)
            let recipe = try await seedRecipe(app, title: "Brot", by: anna)
            let ratings = RatingService(db: app.db, texts: .de)
            try await ratings.set(recipeID: recipe.requireID(), user: anna, stars: 4)
            try await ratings.set(recipeID: recipe.requireID(), user: anna, stars: nil)
            #expect(try await RecipeRating.query(on: app.db).count() == 0)
        }
    }

    @Test func oneRatingPerUserAndRecipe() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app)
            let recipe = try await seedRecipe(app, title: "Brot", by: anna)
            let ratings = RatingService(db: app.db, texts: .de)
            try await ratings.set(recipeID: recipe.requireID(), user: anna, stars: 2)
            try await ratings.set(recipeID: recipe.requireID(), user: anna, stars: 5)
            #expect(try await RecipeRating.query(on: app.db).count() == 1)
            #expect(try await ratings.stars(recipeID: recipe.requireID(), userID: anna.requireID()) == 5)
        }
    }

    @Test func everyoneSeesOnlyTheirOwnStars() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app, subject: "anna")
            let bea = try await createUser(app, subject: "bea", name: "Bea")
            let recipe = try await seedRecipe(app, title: "Brot", by: anna)
            let ratings = RatingService(db: app.db, texts: .de)
            try await ratings.set(recipeID: recipe.requireID(), user: anna, stars: 5)
            try await ratings.set(recipeID: recipe.requireID(), user: bea, stars: 2)
            let service = RecipeService(db: app.db, texts: .de)
            #expect(try await service.list(query: nil, sort: .newest, for: anna.requireID()).first?.myStars == 5)
            #expect(try await service.list(query: nil, sort: .newest, for: bea.requireID()).first?.myStars == 2)
            let carl = try await createUser(app, subject: "carl", name: "Carl")
            let none = try await service.list(query: nil, sort: .newest, for: carl.requireID()).first?.myStars
            #expect(none == nil)
        }
    }
}
