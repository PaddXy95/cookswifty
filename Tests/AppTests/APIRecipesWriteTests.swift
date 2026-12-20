@testable import App
import Fluent
import Foundation
import Testing
import Vapor
import VaporTesting

@Suite("APIRecipesWrite")
struct APIRecipesWriteTests {
    let input: [String: Any] = [
        "title": "Apfelkuchen", "servings": "12 Stück", "prepMinutes": 20, "source": "Omas Kochbuch",
        "ingredients": [["text": "Teig", "isHeading": true], ["text": "200 g Mehl", "isHeading": false]],
        "instructions": [["text": "Kneten.", "isHeading": false]],
    ]

    @Test func createAndRead() async throws {
        try await withTestApp { app in
            let (token, user) = try await apiToken(app)
            let (status, body) = try await apiSend(app, .POST, "api/v1/recipes", token: token, json: input)
            #expect(status == .created)
            let created = try #require(jsonObject(body))
            #expect(created["title"] as? String == "Apfelkuchen")
            #expect(created["canDelete"] as? Bool == true)
            let recipe = try #require(try await Recipe.query(on: app.db).first())
            #expect(recipe.$createdBy.id == user.id)
            #expect(recipe.ingredients.first == RecipeItem(text: "Teig", isHeading: true))
            #expect(recipe.prepMinutes == 20)
        }
    }

    @Test func createWithPendingImage() async throws {
        try await withTestApp { app in
            let (token, _) = try await apiToken(app)
            let pending = try app.images.saveTemporary(ImageBytes.jpeg, texts: .de)
            var body = input
            body["pendingImage"] = pending
            let (status, response) = try await apiSend(app, .POST, "api/v1/recipes", token: token, json: body)
            #expect(status == .created)
            #expect((jsonObject(response)?["imagePath"] as? String)?.contains("/image?v=") == true)
            #expect(try await Recipe.query(on: app.db).first()?.imageFile == pending)
        }
    }

    @Test func invalidInput422() async throws {
        try await withTestApp { app in
            let (token, _) = try await apiToken(app)
            let (status, body) = try await apiSend(app, .POST, "api/v1/recipes", token: token, json: ["title": "  "])
            #expect(status == .unprocessableEntity)
            #expect(jsonObject(body)?["code"] as? String == "invalid_input")
            #expect(jsonObject(body)?["message"] as? String == Texts.de.titleRequired)
        }
    }

    @Test func updateKeepsImage() async throws {
        try await withTestApp { app in
            let (token, user) = try await apiToken(app)
            let image = try app.images.save(ImageBytes.png, texts: .de)
            let recipe = try await seedRecipe(app, title: "Alt", by: user, imageFile: image)
            let (status, body) = try await apiSend(app, .PUT, "api/v1/recipes/\(try recipe.requireID())", token: token, json: input)
            #expect(status == .ok)
            #expect(jsonObject(body)?["title"] as? String == "Apfelkuchen")
            #expect(try await Recipe.find(recipe.id, on: app.db)?.imageFile == image)
        }
    }

    @Test func deleteRights() async throws {
        try await withTestApp { app in
            let (token, _) = try await apiToken(app)
            let (adminToken, _) = try await apiToken(app, subject: "admin", name: "Admin", isAdmin: true)
            let bea = try await createUser(app, subject: "bea", name: "Bea")
            let image = try app.images.save(ImageBytes.png, texts: .de)
            let recipe = try await seedRecipe(app, title: "Beas Brot", by: bea, imageFile: image)
            let path = "api/v1/recipes/\(try recipe.requireID())"
            #expect(try await apiSend(app, .DELETE, path, token: token).status == .forbidden)
            #expect(try await apiSend(app, .DELETE, path, token: adminToken).status == .noContent)
            #expect(try await Recipe.query(on: app.db).count() == 0)
            #expect(!FileManager.default.fileExists(atPath: try #require(app.images.url(image)).path))
        }
    }

    @Test func uploadReplacesAndRemovesImage() async throws {
        try await withTestApp { app in
            let (token, user) = try await apiToken(app)
            let old = try app.images.save(ImageBytes.png, texts: .de)
            let recipe = try await seedRecipe(app, title: "Brot", by: user, imageFile: old)
            let path = "api/v1/recipes/\(try recipe.requireID())/image"
            #expect(try await apiSend(app, .PUT, path, token: token, bytes: ImageBytes.jpeg).status == .noContent)
            let new = try #require(try await Recipe.find(recipe.id, on: app.db)?.imageFile)
            #expect(new != old && new.hasSuffix(".jpg"))
            #expect(!FileManager.default.fileExists(atPath: try #require(app.images.url(old)).path))
            #expect(try await apiSend(app, .DELETE, path, token: token).status == .noContent)
            #expect(try await Recipe.find(recipe.id, on: app.db)?.imageFile == nil)
            #expect(!FileManager.default.fileExists(atPath: try #require(app.images.url(new)).path))
        }
    }

    @Test func uploadRejectsHTMLAndTooLarge() async throws {
        try await withTestApp { app in
            let (token, user) = try await apiToken(app)
            let recipe = try await seedRecipe(app, title: "Brot", by: user)
            let path = "api/v1/recipes/\(try recipe.requireID())/image"
            #expect(try await apiSend(app, .PUT, path, token: token, bytes: ImageBytes.html).status == .unprocessableEntity)
            let big = ImageBytes.jpeg + Data(count: 13 * 1_024 * 1_024)
            let (status, body) = try await apiSend(app, .PUT, path, token: token, bytes: big)
            #expect(status == .payloadTooLarge)
            #expect(jsonObject(body)?["code"] as? String == "too_large")
            #expect(try await Recipe.find(recipe.id, on: app.db)?.imageFile == nil)
        }
    }

    @Test func ratingSetClearAndRange() async throws {
        try await withTestApp { app in
            let (token, user) = try await apiToken(app)
            let recipe = try await seedRecipe(app, title: "Brot", by: user)
            let path = "api/v1/recipes/\(try recipe.requireID())/rating"
            let (status, body) = try await apiSend(app, .PUT, path, token: token, json: ["stars": 4])
            #expect(status == .ok)
            #expect(jsonObject(body)?["stars"] as? Int == 4)
            let (_, cleared) = try await apiSend(app, .PUT, path, token: token, json: [String: Any]())
            #expect(jsonObject(cleared)?["stars"] == nil)
            #expect(try await apiSend(app, .PUT, path, token: token, json: ["stars": 7]).status == .unprocessableEntity)
        }
    }

    @Test func commentAddAndDelete() async throws {
        try await withTestApp { app in
            let (token, user) = try await apiToken(app)
            let recipe = try await seedRecipe(app, title: "Brot", by: user)
            let path = "api/v1/recipes/\(try recipe.requireID())/comments"
            let (status, body) = try await apiSend(app, .POST, path, token: token, json: ["text": "Lecker"])
            #expect(status == .created)
            let id = try #require(jsonObject(body)?["id"] as? String)
            #expect((jsonObject(body)?["author"] as? [String: Any])?["displayName"] as? String == "Anna")
            #expect(try await apiSend(app, .DELETE, "\(path)/\(id)", token: token).status == .noContent)
            #expect(try await RecipeComment.query(on: app.db).count() == 0)
        }
    }

    @Test func deleteOthersCommentAndWrongRecipe() async throws {
        try await withTestApp { app in
            let (token, user) = try await apiToken(app)
            let bea = try await createUser(app, subject: "bea", name: "Bea")
            let recipe = try await seedRecipe(app, title: "Brot", by: user)
            let other = try await seedRecipe(app, title: "Tee", by: user)
            try await CommentService(db: app.db, texts: .de).add(recipeID: recipe.requireID(), user: bea, text: "Bea", now: .now)
            let comment = try #require(try await RecipeComment.query(on: app.db).first())
            #expect(try await apiSend(app, .DELETE, "api/v1/recipes/\(try recipe.requireID())/comments/\(try comment.requireID())",
                                      token: token).status == .forbidden)
            #expect(try await apiSend(app, .DELETE, "api/v1/recipes/\(try other.requireID())/comments/\(try comment.requireID())",
                                      token: token).status == .notFound)
        }
    }
}
