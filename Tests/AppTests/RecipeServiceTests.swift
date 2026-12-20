@testable import App
import Fluent
import Foundation
import Testing
import Vapor
import VaporTesting

@Suite("RecipeService")
struct RecipeServiceTests {
    func service(_ app: Application) -> RecipeService { RecipeService(db: app.db, texts: .de) }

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

    @Test func createAndFind() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app)
            let input = RecipeInput(title: "  Apfelkuchen ", description: " lecker ", servings: "8 Stück", prepMinutes: 20,
                                    cookMinutes: 45, sourceURL: "https://example.org/kuchen",
                                    ingredients: [RecipeItem(text: "Äpfel", isHeading: false)],
                                    instructions: [RecipeItem(text: "Backen.", isHeading: false)])
            let created = try await service(app).create(input, by: anna, imageFile: nil)
            let found = try await service(app).find(created.requireID())
            #expect(found.title == "Apfelkuchen")
            #expect(found.descriptionText == "lecker")
            #expect(found.ingredients == [RecipeItem(text: "Äpfel", isHeading: false)])
            #expect(found.$createdBy.id == anna.id)
        }
    }

    @Test func validationTrimsAndLimits() async throws {
        let texts = Texts.de
        #expect(throws: (any Error).self) { try RecipeService.validate(RecipeInput(title: "  "), texts: texts) }
        #expect(throws: (any Error).self) { try RecipeService.validate(RecipeInput(title: String(repeating: "x", count: 201)), texts: texts) }
        #expect(throws: (any Error).self) { try RecipeService.validate(RecipeInput(title: "x", sourceURL: "ftp://x"), texts: texts) }
        #expect(throws: (any Error).self) { try RecipeService.validate(RecipeInput(title: "x", cookMinutes: 10_081), texts: texts) }
        #expect(throws: (any Error).self) { try RecipeService.validate(RecipeInput(title: "x", prepMinutes: -1), texts: texts) }
        let many = Array(repeating: RecipeItem(text: "x", isHeading: false), count: 501)
        #expect(throws: (any Error).self) { try RecipeService.validate(RecipeInput(title: "x", ingredients: many), texts: texts) }
        let ok = try RecipeService.validate(RecipeInput(title: " x ", description: "  ", sourceURL: "",
                                                        ingredients: [RecipeItem(text: "  ", isHeading: false)]), texts: texts)
        #expect(ok.title == "x")
        #expect(ok.description == nil)
        #expect(ok.sourceURL == nil)
        #expect(ok.ingredients.isEmpty)
    }

    @Test func searchMatchesTitleAndIngredients() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app)
            try await seedRecipe(app, title: "Apfelkuchen", by: anna)
            try await seedRecipe(app, title: "Dal", ingredients: ["Linsen", "Apfelessig"], by: anna)
            try await seedRecipe(app, title: "Brot", by: anna)
            let titles = try await service(app).list(query: "apfel", sort: .title, for: anna.requireID()).map(\.title)
            #expect(titles == ["Apfelkuchen", "Dal"])
        }
    }

    @Test func searchIgnoresCaseIncludingUmlauts() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app)
            try await seedRecipe(app, title: "Käsekuchen", by: anna)
            try await seedRecipe(app, title: "Spätzle", ingredients: ["Käse"], by: anna)
            #expect(try await service(app).list(query: "käse", sort: .title, for: anna.requireID()).count == 2)
            #expect(try await service(app).list(query: "KÄSE", sort: .title, for: anna.requireID()).count == 2)
            #expect(try await service(app).list(query: "SPÄTZLE", sort: .title, for: anna.requireID()).count == 1)
        }
    }

    @Test func searchEscapesWildcards() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app)
            try await seedRecipe(app, title: "100% Roggen", by: anna)
            try await seedRecipe(app, title: "Brot", by: anna)
            try await seedRecipe(app, title: "a_b", by: anna)
            #expect(try await service(app).list(query: "%", sort: .title, for: anna.requireID()).map(\.title) == ["100% Roggen"])
            #expect(try await service(app).list(query: "_", sort: .title, for: anna.requireID()).map(\.title) == ["a_b"])
        }
    }

    @Test func sortNewestTitleRating() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app)
            let a = try await seedRecipe(app, title: "Brot", by: anna, createdAt: Date(timeIntervalSince1970: 3_000))
            let b = try await seedRecipe(app, title: "apfel", by: anna, createdAt: Date(timeIntervalSince1970: 2_000))
            let c = try await seedRecipe(app, title: "Curry", by: anna, createdAt: Date(timeIntervalSince1970: 1_000))
            let ratings = RatingService(db: app.db, texts: .de)
            try await ratings.set(recipeID: c.requireID(), user: anna, stars: 5)
            try await ratings.set(recipeID: b.requireID(), user: anna, stars: 3)
            #expect(try await service(app).list(query: nil, sort: .newest, for: anna.requireID()).map(\.title) == ["Brot", "apfel", "Curry"])
            #expect(try await service(app).list(query: nil, sort: .title, for: anna.requireID()).map(\.title) == ["apfel", "Brot", "Curry"])
            let byRating = try await service(app).list(query: nil, sort: .rating, for: anna.requireID())
            #expect(byRating.map(\.title) == ["Curry", "apfel", "Brot"])
            #expect(byRating[0].myStars == 5)
            #expect(byRating[2].myStars == nil)
            _ = a
        }
    }

    @Test func randomRespectsQueryAndExclusion() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app)
            let k1 = try await seedRecipe(app, title: "Apfelkuchen", by: anna)
            let k2 = try await seedRecipe(app, title: "Käsekuchen", by: anna)
            try await seedRecipe(app, title: "Brot", by: anna)
            let kuchen: Set<UUID> = [try k1.requireID(), try k2.requireID()]
            for _ in 0..<50 {
                let id = try #require(try await service(app).randomID(query: "kuchen", excluding: nil))
                #expect(kuchen.contains(id))
                let other = try #require(try await service(app).randomID(query: "kuchen", excluding: k1.requireID()))
                #expect(other == (try k2.requireID()))
            }
            let only = try await service(app).randomID(query: "brot", excluding: nil)
            let again = try await service(app).randomID(query: "brot", excluding: only)
            #expect(again == only)
        }
    }

    @Test func randomWithoutRecipesIsNil() async throws {
        try await withTestApp { app in
            let id = try await service(app).randomID(query: nil, excluding: nil)
            #expect(id == nil)
        }
    }

    @Test func deleteOnlyByCreatorOrAdmin() async throws {
        try await withTestApp { app in
            let admin = try await createUser(app, subject: "admin", isAdmin: true)
            let anna = try await createUser(app, subject: "anna")
            let bea = try await createUser(app, subject: "bea")
            let recipe = try await seedRecipe(app, title: "Brot", by: anna, imageFile: "x.jpg")
            await expectStatus(.forbidden) { _ = try await service(app).delete(recipe.requireID(), by: bea) }
            #expect(try await service(app).delete(recipe.requireID(), by: anna) == "x.jpg")
            let other = try await seedRecipe(app, title: "Dal", by: anna)
            let noImage = try await service(app).delete(other.requireID(), by: admin)
            #expect(noImage == nil)
            #expect(try await Recipe.query(on: app.db).count() == 0)
        }
    }

    @Test func findUnknownIs404() async throws {
        try await withTestApp { app in
            await expectStatus(.notFound) { _ = try await service(app).find(UUID()) }
        }
    }

    @Test func updateChangesFields() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app)
            let recipe = try await seedRecipe(app, title: "Brot", by: anna)
            let updated = try await service(app).update(recipe.requireID(), with: RecipeInput(title: "Sauerteigbrot", ingredients: [RecipeItem(text: "Roggen", isHeading: false)]))
            #expect(updated.title == "Sauerteigbrot")
            #expect(try await service(app).list(query: "roggen", sort: .title, for: anna.requireID()).count == 1)
        }
    }

    @Test func deleteRemovesRatings() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app)
            let recipe = try await seedRecipe(app, title: "Brot", by: anna)
            try await RatingService(db: app.db, texts: .de).set(recipeID: recipe.requireID(), user: anna, stars: 4)
            _ = try await service(app).delete(recipe.requireID(), by: anna)
            #expect(try await RecipeRating.query(on: app.db).count() == 0)
        }
    }

    @Test func deletingUserKeepsRecipesWithoutCreator() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app)
            try await seedRecipe(app, title: "Brot", by: anna)
            try await anna.delete(on: app.db)
            let recipe = try #require(try await Recipe.query(on: app.db).first())
            #expect(recipe.$createdBy.id == nil)
        }
    }
}
