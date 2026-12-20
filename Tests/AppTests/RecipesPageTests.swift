@testable import App
import Fluent
import Foundation
import OIDCKitTesting
import Testing
import Vapor
import VaporTesting

@Suite("RecipesPage")
struct RecipesPageTests {
    func signedIn(_ app: Application, _ fake: FakeOIDCProvider) async throws -> (HTTPHeaders, User) {
        let headers = try await login(app, fake)
        let user = try #require(try await User.query(on: app.db).first())
        return (headers, user)
    }

    @Test func listShowsCardsWithStars() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let (headers, user) = try await signedIn(app, fake)
            let recipe = try await seedRecipe(app, title: "Apfelkuchen", by: user)
            try await RatingService(db: app.db, texts: .de).set(recipeID: recipe.requireID(), user: user, stars: 4)
            let page = try await browserGet(app, "/", headers: headers)
            #expect(page.status == .ok)
            #expect(page.body.contains("Apfelkuchen"))
            #expect(page.body.contains("/recipes/\(try recipe.requireID())"))
            #expect(page.body.contains("★ 4"))
            #expect(page.body.contains(#"id="recipe-grid""#))
        }
    }

    @Test func pagesHaveLoadingBarAndLazyImages() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let (headers, user) = try await signedIn(app, fake)
            let image = try app.images.save(ImageBytes.jpeg, texts: .de)
            _ = try await RecipeService(db: app.db, texts: .de).create(RecipeInput(title: "Brot"), by: user, imageFile: image)
            let page = try await browserGet(app, "/", headers: headers)
            #expect(page.body.contains(#"<div id="page-loader" class="page-loader htmx-indicator" aria-hidden="true">"#))
            #expect(page.body.contains(##"hx-indicator="#page-loader""##))
            #expect(page.body.contains("/js/loader.js"))
            #expect(page.body.contains(#"class="card-image" src="/images/\#(image)" alt="" loading="lazy" decoding="async""#))
        }
    }

    @Test func bareServingsNumberGetsAUnit() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let (headers, user) = try await signedIn(app, fake)
            let service = RecipeService(db: app.db, texts: .de)
            _ = try await service.create(RecipeInput(title: "Dip", servings: "6"), by: user, imageFile: nil)
            _ = try await service.create(RecipeInput(title: "Tee", servings: "1"), by: user, imageFile: nil)
            _ = try await service.create(RecipeInput(title: "Kekse", servings: "20 Stück"), by: user, imageFile: nil)
            let page = try await browserGet(app, "/", headers: headers)
            #expect(page.body.contains(">6 Portionen<"))
            #expect(page.body.contains(">1 Portion<"))
            #expect(page.body.contains(">20 Stück<"))
        }
    }

    @Test func requiresLogin() async throws {
        try await withTestApp { app in
            let page = try await browserGet(app, "/", headers: .sameOrigin)
            #expect(page.status == .seeOther)
            #expect(page.location == "/login")
        }
    }

    @Test func searchFragmentForHTMX() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let (headers, user) = try await signedIn(app, fake)
            try await seedRecipe(app, title: "Apfelkuchen", by: user)
            try await seedRecipe(app, title: "Brot", by: user)
            let page = try await browserGet(app, "/?q=kuchen", headers: headers.adding(["HX-Request": "true", "HX-Target": "recipe-grid"]))
            #expect(page.status == .ok)
            #expect(!page.body.contains("<html"))
            #expect(page.body.contains(#"id="recipe-grid""#))
            #expect(page.body.contains("Apfelkuchen"))
            #expect(!page.body.contains("Brot"))
        }
    }

    @Test func searchFieldKeepsQueryAndSort() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let (headers, user) = try await signedIn(app, fake)
            try await seedRecipe(app, title: "Brot", by: user)
            let page = try await browserGet(app, "/?q=br&sort=title", headers: headers)
            #expect(page.body.contains(#"value="br""#))
            #expect(page.body.contains(#"<input type="radio" name="sort" value="title" checked"#))
            #expect(page.body.contains(#"href="/random?q=br""#))
        }
    }

    @Test func headerHasRandomAndNewRecipe() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let (headers, user) = try await signedIn(app, fake)
            let recipe = try await seedRecipe(app, title: "Brot", by: user)
            let page = try await browserGet(app, "/recipes/\(try recipe.requireID())", headers: headers)
            #expect(page.body.contains(#"class="site-header""#))
            #expect(page.body.contains(#"aria-label="\#(Texts.de.random)" href="/random""#))
            #expect(page.body.contains(#"href="/recipes/new""#))
        }
    }

    @Test func cardShowsTimeAndServings() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let (headers, user) = try await signedIn(app, fake)
            let input = RecipeInput(title: "Dal", servings: "4", prepMinutes: 20, cookMinutes: 45)
            _ = try await RecipeService(db: app.db, texts: .de).create(input, by: user, imageFile: nil)
            let page = try await browserGet(app, "/", headers: headers)
            #expect(page.body.contains(Texts.de.minutes(65)))
            #expect(page.body.contains(">4 Portionen<"))
        }
    }

    @Test func emptyCollectionHidesRandom() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let (headers, _) = try await signedIn(app, fake)
            let page = try await browserGet(app, "/", headers: headers)
            #expect(page.body.contains(Texts.de.emptyCollection))
            #expect(!page.body.contains("/random"))
        }
    }

    @Test func noResultsMessage() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let (headers, user) = try await signedIn(app, fake)
            try await seedRecipe(app, title: "Brot", by: user)
            let page = try await browserGet(app, "/?q=pizza", headers: headers)
            #expect(page.body.contains(Texts.de.noResults("pizza")))
        }
    }

    @Test func randomRedirectsToMatchingRecipe() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let (headers, user) = try await signedIn(app, fake)
            let kuchen = try await seedRecipe(app, title: "Apfelkuchen", by: user)
            try await seedRecipe(app, title: "Brot", by: user)
            let result = try await browserGet(app, "/random?q=kuchen", headers: headers)
            #expect(result.status == .seeOther)
            #expect(result.location == "/recipes/\(try kuchen.requireID())")
        }
    }

    @Test func randomWithNotSkipsCurrent() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let (headers, user) = try await signedIn(app, fake)
            let a = try await seedRecipe(app, title: "A", by: user)
            let b = try await seedRecipe(app, title: "B", by: user)
            for _ in 0..<10 {
                let result = try await browserGet(app, "/random?not=\(try a.requireID())", headers: headers)
                #expect(result.location == "/recipes/\(try b.requireID())")
            }
        }
    }

    @Test func randomWithoutMatchesGoesHome() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let (headers, _) = try await signedIn(app, fake)
            let result = try await browserGet(app, "/random?q=x", headers: headers)
            #expect(result.status == .seeOther)
            #expect(result.location == "/?q=x")
        }
    }

    @Test func adminLinkOnlyForAdmins() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let admin = try await login(app, fake, subject: "first")
            #expect(try await browserGet(app, "/", headers: admin).body.contains(#"href="/admin/users""#))
            let other = try await login(app, fake, subject: "second", name: "Bea")
            #expect(!(try await browserGet(app, "/", headers: other).body.contains(#"href="/admin/users""#)))
        }
    }

    @Test func pageEscapesTitles() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let (headers, user) = try await signedIn(app, fake)
            try await seedRecipe(app, title: "<script>alert(1)</script>", by: user)
            let page = try await browserGet(app, "/", headers: headers)
            #expect(!page.body.contains("<script>alert(1)"))
            #expect(page.body.contains("&lt;script&gt;"))
        }
    }

    @Test func englishTexts() async throws {
        var config = AppConfig.testing
        config.language = .en
        let fake = FakeOIDCProvider()
        try await withTestApp(config: config, oidc: fake) { app in
            let (headers, user) = try await signedIn(app, fake)
            try await seedRecipe(app, title: "Bread", by: user)
            let page = try await browserGet(app, "/", headers: headers)
            #expect(page.body.contains(Texts.en.random))
            #expect(page.body.contains(Texts.en.navNewRecipe))
            #expect(!page.body.contains(Texts.de.navRecipes))
        }
    }
}
