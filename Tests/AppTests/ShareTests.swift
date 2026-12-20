@testable import App
import Fluent
import Foundation
import OIDCKitTesting
import Testing
import Vapor
import VaporTesting

@Suite("Share")
struct ShareTests {
    func sharedRecipe(_ app: Application, _ headers: HTTPHeaders) async throws -> (Recipe, String) {
        let user = try #require(try await User.query(on: app.db).first())
        let image = try app.images.save(ImageBytes.png, texts: .de)
        let recipe = try await seedRecipe(app, title: "Omas Brot", ingredients: ["500 g Mehl"], by: user, imageFile: image)
        try await CommentService(db: app.db, texts: .de).add(recipeID: recipe.requireID(), user: user, text: "Geheimer Kommentar", now: .now)
        let result = try await browserPost(app, "/recipes/\(try recipe.requireID())/share", form: [:], headers: headers)
        #expect(result.status == .seeOther)
        let token = try #require(try await Recipe.find(recipe.id, on: app.db)?.shareToken)
        return (recipe, token)
    }

    @Test func shareCreatesOneLink() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let (recipe, token) = try await sharedRecipe(app, headers)
            #expect(token.count == 22)
            _ = try await browserPost(app, "/recipes/\(try recipe.requireID())/share", form: [:], headers: headers)
            #expect(try await Recipe.find(recipe.id, on: app.db)?.shareToken == token)
            let page = try await browserGet(app, "/recipes/\(try recipe.requireID())", headers: headers)
            #expect(page.body.contains(#"data-share-url="http://localhost:8080/s/\#(token)""#))
            #expect(page.body.contains(Texts.de.shareEnd))
        }
    }

    @Test func publicPageWithoutLogin() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let (_, token) = try await sharedRecipe(app, headers)
            try await app.testing().test(.GET, "s/\(token)") { res async in
                #expect(res.status == .ok)
                let body = res.body.string
                #expect(body.contains("Omas Brot"))
                #expect(body.contains("Mehl"))
                #expect(body.contains(#"src="/s/\#(token)/image""#))
                #expect(body.contains(#"<meta name="robots" content="noindex">"#))
                #expect(res.headers.first(name: "X-Robots-Tag") == "noindex")
                #expect(!body.contains("Geheimer Kommentar"))
                #expect(!body.contains(Texts.de.yourRating))
                #expect(!body.contains("/edit"))
                #expect(!body.contains("/images/"))
                #expect(!body.contains(Texts.de.navRecipes))
            }
            try await app.testing().test(.GET, "s/\(token)/image") { res async in
                #expect(res.status == .ok)
                #expect(res.headers.contentType == .png)
            }
        }
    }

    @Test func endingTheShareEndsTheLink() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let (recipe, token) = try await sharedRecipe(app, headers)
            _ = try await browserPost(app, "/recipes/\(try recipe.requireID())/unshare", form: [:], headers: headers)
            #expect(try await Recipe.find(recipe.id, on: app.db)?.shareToken == nil)
            try await app.testing().test(.GET, "s/\(token)") { res async in #expect(res.status == .notFound) }
            try await app.testing().test(.GET, "s/\(token)/image") { res async in #expect(res.status == .notFound) }
        }
    }

    @Test func unknownOrMalformedToken404() async throws {
        try await withTestApp { app in
            for path in ["s/AAAAAAAAAAAAAAAAAAAAAA", "s/x", "s/..%2F..%2Fetc", "s/AAAAAAAAAAAAAAAAAAAAAA/image"] {
                try await app.testing().test(.GET, path) { res async in #expect([.notFound, .forbidden].contains(res.status), "\(path)") }
            }
        }
    }

    @Test func sharingNeedsLoginAndOrigin() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            var headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            let recipe = try await seedRecipe(app, title: "Tee", by: user)
            headers.remove(name: .origin)
            #expect(try await browserPost(app, "/recipes/\(try recipe.requireID())/share", form: [:], headers: headers).status == .forbidden)
            let anonymous = try await browserPost(app, "/recipes/\(try recipe.requireID())/share", form: [:], headers: .sameOrigin)
            #expect(anonymous.status == .seeOther)
            #expect(try await Recipe.find(recipe.id, on: app.db)?.shareToken == nil)
        }
    }
}
