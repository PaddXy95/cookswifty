@testable import App
import Fluent
import Foundation
import Testing
import Vapor
import VaporTesting

@Suite("APIRecipesRead")
struct APIRecipesReadTests {
    func get(_ app: Application, _ path: String, token: String) async throws -> (HTTPStatus, ByteBuffer, HTTPHeaders) {
        var result: (HTTPStatus, ByteBuffer, HTTPHeaders) = (.internalServerError, ByteBuffer(), [:])
        try await app.testing().test(.GET, path, headers: .bearer(token)) { res async in result = (res.status, res.body, res.headers) }
        return result
    }

    @Test func listPagesThroughAll() async throws {
        try await withTestApp { app in
            let (token, user) = try await apiToken(app)
            for index in 0..<120 {
                try await seedRecipe(app, title: "R\(index)", by: user, createdAt: Date(timeIntervalSince1970: Double(index)))
            }
            var path = "api/v1/recipes?limit=50"
            var counts: [Int] = []
            var titles: [String] = []
            while true {
                let (status, body, _) = try await get(app, path, token: token)
                #expect(status == .ok)
                let page = try #require(jsonObject(body))
                let items = page["items"] as? [[String: Any]] ?? []
                counts.append(items.count)
                titles += items.compactMap { $0["title"] as? String }
                guard let cursor = page["nextCursor"] as? String else { break }
                path = "api/v1/recipes?limit=50&cursor=\(cursor)"
            }
            #expect(counts == [50, 50, 20])
            #expect(titles.first == "R119")
            #expect(Set(titles).count == 120)
        }
    }

    @Test func listSearchAndSort() async throws {
        try await withTestApp { app in
            let (token, user) = try await apiToken(app)
            try await seedRecipe(app, title: "Zimtschnecken", ingredients: ["Zimt"], by: user)
            try await seedRecipe(app, title: "Apfelkuchen", ingredients: ["Zimt", "Äpfel"], by: user)
            try await seedRecipe(app, title: "Brot", by: user)
            let (_, body, _) = try await get(app, "api/v1/recipes?q=zimt&sort=title", token: token)
            let titles = (jsonObject(body)?["items"] as? [[String: Any]] ?? []).compactMap { $0["title"] as? String }
            #expect(titles == ["Apfelkuchen", "Zimtschnecken"])
        }
    }

    @Test func badCursorAndLimit() async throws {
        try await withTestApp { app in
            let (token, _) = try await apiToken(app)
            for path in ["api/v1/recipes?cursor=abc", "api/v1/recipes?limit=0", "api/v1/recipes?limit=1000", "api/v1/recipes?sort=best"] {
                let (status, body, _) = try await get(app, path, token: token)
                #expect(status == .badRequest, "\(path)")
                #expect(jsonObject(body)?["code"] as? String == "invalid_input", "\(path)")
            }
        }
    }

    @Test func myStarsOnlyOwn() async throws {
        try await withTestApp { app in
            let (token, user) = try await apiToken(app)
            let bea = try await createUser(app, subject: "bea", name: "Bea")
            let recipe = try await seedRecipe(app, title: "Brot", by: user)
            try await RatingService(db: app.db, texts: .de).set(recipeID: recipe.requireID(), user: bea, stars: 2)
            let (_, body, _) = try await get(app, "api/v1/recipes", token: token)
            let item = try #require((jsonObject(body)?["items"] as? [[String: Any]])?.first)
            #expect(item["myStars"] == nil)
            try await RatingService(db: app.db, texts: .de).set(recipeID: recipe.requireID(), user: user, stars: 5)
            let (_, again, _) = try await get(app, "api/v1/recipes/\(try recipe.requireID())", token: token)
            #expect(jsonObject(again)?["myStars"] as? Int == 5)
        }
    }

    @Test func randomRespectsQuery() async throws {
        try await withTestApp { app in
            let (token, user) = try await apiToken(app)
            let tea = try await seedRecipe(app, title: "Tee", by: user)
            try await seedRecipe(app, title: "Brot", by: user)
            let (status, body, _) = try await get(app, "api/v1/recipes/random?q=tee", token: token)
            #expect(status == .ok)
            #expect(jsonObject(body)?["id"] as? String == (try tea.requireID()).uuidString)
            #expect(try await get(app, "api/v1/recipes/random?q=nichts", token: token).0 == .notFound)
        }
    }

    @Test func detailHasCommentsAndRights() async throws {
        try await withTestApp { app in
            let (token, user) = try await apiToken(app)
            let bea = try await createUser(app, subject: "bea", name: "Bea")
            let recipe = try await seedRecipe(app, title: "Brot", ingredients: ["500 g Mehl"], by: bea)
            let comments = CommentService(db: app.db, texts: .de)
            try await comments.add(recipeID: recipe.requireID(), user: bea, text: "Von Bea", now: Date(timeIntervalSince1970: 1_000))
            try await comments.add(recipeID: recipe.requireID(), user: user, text: "Von mir", now: Date(timeIntervalSince1970: 2_000))
            let (status, body, _) = try await get(app, "api/v1/recipes/\(try recipe.requireID())", token: token)
            #expect(status == .ok)
            let detail = try #require(jsonObject(body))
            #expect(detail["title"] as? String == "Brot")
            #expect(detail["canDelete"] as? Bool == false)
            #expect((detail["createdBy"] as? [String: Any])?["displayName"] as? String == "Bea")
            #expect((detail["ingredients"] as? [[String: Any]])?.first?["text"] as? String == "500 g Mehl")
            let list = detail["comments"] as? [[String: Any]] ?? []
            #expect(list.map { $0["text"] as? String } == ["Von mir", "Von Bea"])
            #expect(list.map { $0["canDelete"] as? Bool } == [true, false])
        }
    }

    @Test func plainTextSourceHasNoLink() async throws {
        try await withTestApp { app in
            let (token, user) = try await apiToken(app)
            let service = RecipeService(db: app.db, texts: .de)
            let text = try await service.create(RecipeInput(title: "A", sourceURL: "Omas Kochbuch"), by: user, imageFile: nil)
            let web = try await service.create(RecipeInput(title: "B", sourceURL: "https://example.org/b"), by: user, imageFile: nil)
            let (_, first, _) = try await get(app, "api/v1/recipes/\(try text.requireID())", token: token)
            #expect(jsonObject(first)?["source"] as? String == "Omas Kochbuch")
            #expect(jsonObject(first)?["sourceLink"] == nil)
            let (_, second, _) = try await get(app, "api/v1/recipes/\(try web.requireID())", token: token)
            #expect(jsonObject(second)?["sourceLink"] as? String == "https://example.org/b")
        }
    }

    @Test func imageServedWithType() async throws {
        try await withTestApp { app in
            let (token, user) = try await apiToken(app)
            let image = try app.images.save(ImageBytes.png, texts: .de)
            let recipe = try await seedRecipe(app, title: "Brot", by: user, imageFile: image)
            let (_, list, _) = try await get(app, "api/v1/recipes", token: token)
            let path = try #require((jsonObject(list)?["items"] as? [[String: Any]])?.first?["imagePath"] as? String)
            #expect(path.hasPrefix("/api/v1/recipes/\(try recipe.requireID())/image?v="))
            let (status, body, headers) = try await get(app, String(path.dropFirst()), token: token)
            #expect(status == .ok)
            #expect(headers.contentType == .png)
            #expect(headers.first(name: "X-Content-Type-Options") == "nosniff")
            #expect(Data(body.readableBytesView) == ImageBytes.png)
        }
    }

    @Test func noImageAndUnknownRecipe404() async throws {
        try await withTestApp { app in
            let (token, user) = try await apiToken(app)
            let recipe = try await seedRecipe(app, title: "Brot", by: user)
            #expect(try await get(app, "api/v1/recipes/\(try recipe.requireID())/image", token: token).0 == .notFound)
            #expect(try await get(app, "api/v1/recipes/\(UUID())", token: token).0 == .notFound)
            #expect(try await get(app, "api/v1/recipes/kein-uuid", token: token).0 == .notFound)
        }
    }

    @Test func requiresToken() async throws {
        try await withTestApp { app in
            try await app.testing().test(.GET, "api/v1/recipes") { res async in
                #expect(res.status == .unauthorized)
            }
        }
    }
}
