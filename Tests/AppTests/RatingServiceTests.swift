@testable import App
import Fluent
import Foundation
import Testing
import Vapor
import VaporTesting

@Suite("RatingService")
struct RatingServiceTests {
    @Test func setStarsAndComment() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app)
            let recipe = try await seedRecipe(app, title: "Brot", by: anna)
            let ratings = RatingService(db: app.db, texts: .de)
            try await ratings.set(recipeID: recipe.requireID(), user: anna, stars: 4, comment: "  knusprig  ")
            let views = try await ratings.ratings(for: recipe.requireID())
            #expect(views.count == 1)
            #expect(views[0].stars == 4)
            #expect(views[0].comment == "knusprig")
            #expect(views[0].displayName == "Anna")
        }
    }

    @Test func starsOutOfRangeRejected() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app)
            let recipe = try await seedRecipe(app, title: "Brot", by: anna)
            let ratings = RatingService(db: app.db, texts: .de)
            for stars in [0, 6] {
                do {
                    try await ratings.set(recipeID: recipe.requireID(), user: anna, stars: stars, comment: nil)
                    Issue.record("expected 422")
                } catch let error as any AbortError {
                    #expect(error.status == .unprocessableEntity)
                }
            }
        }
    }

    @Test func commentTooLongRejected() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app)
            let recipe = try await seedRecipe(app, title: "Brot", by: anna)
            await #expect(throws: (any Error).self) {
                try await RatingService(db: app.db, texts: .de).set(recipeID: recipe.requireID(), user: anna, stars: nil,
                                                                     comment: String(repeating: "x", count: 5_001))
            }
        }
    }

    @Test func emptyRatingDeletesRow() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app)
            let recipe = try await seedRecipe(app, title: "Brot", by: anna)
            let ratings = RatingService(db: app.db, texts: .de)
            try await ratings.set(recipeID: recipe.requireID(), user: anna, stars: 4, comment: nil)
            try await ratings.set(recipeID: recipe.requireID(), user: anna, stars: nil, comment: "   ")
            #expect(try await RecipeRating.query(on: app.db).count() == 0)
        }
    }

    @Test func oneRatingPerUserAndRecipe() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app)
            let recipe = try await seedRecipe(app, title: "Brot", by: anna)
            let ratings = RatingService(db: app.db, texts: .de)
            try await ratings.set(recipeID: recipe.requireID(), user: anna, stars: 2, comment: nil)
            try await ratings.set(recipeID: recipe.requireID(), user: anna, stars: 5, comment: "doch gut")
            let views = try await ratings.ratings(for: recipe.requireID())
            #expect(views.count == 1)
            #expect(views[0].stars == 5)
        }
    }

    @Test func averageCountsOnlyStars() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app, subject: "anna")
            let bea = try await createUser(app, subject: "bea", name: "Bea")
            let carl = try await createUser(app, subject: "carl", name: "Carl")
            let recipe = try await seedRecipe(app, title: "Brot", by: anna)
            let ratings = RatingService(db: app.db, texts: .de)
            try await ratings.set(recipeID: recipe.requireID(), user: anna, stars: 4, comment: nil)
            try await ratings.set(recipeID: recipe.requireID(), user: bea, stars: 5, comment: nil)
            try await ratings.set(recipeID: recipe.requireID(), user: carl, stars: nil, comment: "nicht probiert")
            let summary = try #require(try await RecipeService(db: app.db, texts: .de).list(query: nil, sort: .newest).first)
            #expect(summary.averageStars == 4.5)
            #expect(summary.ratingCount == 2)
        }
    }
}
