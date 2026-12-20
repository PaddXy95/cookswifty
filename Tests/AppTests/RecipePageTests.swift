@testable import App
import Fluent
import Foundation
import OIDCKitTesting
import Testing
import Vapor
import VaporTesting

@Suite("RecipePage")
struct RecipePageTests {
    func fullRecipe(_ app: Application, by user: User) async throws -> Recipe {
        let input = RecipeInput(title: "Apfelkuchen", description: "Der beste.", servings: "12 Stück", prepMinutes: 20,
                                cookMinutes: 90, sourceURL: "https://www.example.org/kuchen",
                                ingredients: [RecipeItem(text: "Teig", isHeading: true), RecipeItem(text: "200 g Mehl", isHeading: false),
                                              RecipeItem(text: "Belag", isHeading: true), RecipeItem(text: "1 kg Äpfel", isHeading: false)],
                                instructions: [RecipeItem(text: "Teig kneten.", isHeading: false), RecipeItem(text: "Ruhen lassen.", isHeading: false),
                                               RecipeItem(text: "Belag", isHeading: true), RecipeItem(text: "Äpfel schälen.", isHeading: false)])
        return try await RecipeService(db: app.db, texts: .de).create(input, by: user, imageFile: nil)
    }

    @Test func showsIngredientsHeadingsAndNumberedSteps() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            let recipe = try await fullRecipe(app, by: user)
            let page = try await browserGet(app, "/recipes/\(try recipe.requireID())", headers: headers)
            #expect(page.status == .ok)
            #expect(page.body.contains("<h3>Teig</h3>"))
            #expect(page.body.contains(#"<li data-qty="200"><span class="qty">200</span> g Mehl</li>"#))
            #expect(page.body.contains(#"<ol start="3""#))
            #expect(page.body.contains("12 Stück"))
            #expect(page.body.contains(Texts.de.minutes(110)))
            #expect(page.body.contains(Texts.de.timeLabel))
            #expect(page.body.contains("Der beste."))
        }
    }

    @Test func minutesFormat() {
        #expect(Texts.de.minutes(45) == "45 Min.")
        #expect(Texts.de.minutes(90) == "1 Std. 30 Min.")
        #expect(Texts.de.minutes(120) == "2 Std.")
        #expect(Texts.en.minutes(90) == "1 h 30 min")
    }

    @Test func ratingShownOnceAtTheTop() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            let recipe = try await fullRecipe(app, by: user)
            try await RatingService(db: app.db, texts: .de).set(recipeID: recipe.requireID(), user: user, stars: 3)
            let page = try await browserGet(app, "/recipes/\(try recipe.requireID())", headers: headers)
            #expect(page.body.components(separatedBy: #"id="my-rating""#).count == 2)
            #expect(page.body.contains(#"id="my-rating" class="tile my-rating""#))
            #expect(page.body.contains(#"aria-label="\#(Texts.de.clearRating)""#))
            #expect(!page.body.contains(#"<span class="tile-label">\#(Texts.de.ratingLabel)</span>"#))
            #expect(!page.body.contains(Texts.de.myStars(3)))
            let rating = try #require(page.body.range(of: #"id="my-rating""#))
            let tabs = try #require(page.body.range(of: #"class="tabs""#))
            #expect(rating.lowerBound < tabs.lowerBound)
        }
    }

    @Test func freeTextSourceIsShownWithoutLink() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            let recipe = try await RecipeService(db: app.db, texts: .de)
                .create(RecipeInput(title: "Brot", sourceURL: "Omas Kochbuch S. 42"), by: user, imageFile: nil)
            let page = try await browserGet(app, "/recipes/\(try recipe.requireID())", headers: headers)
            #expect(page.body.contains("Omas Kochbuch S. 42"))
            #expect(!page.body.contains(#"href="Omas"#))
            let form = try await browserGet(app, "/recipes/\(try recipe.requireID())/edit", headers: headers)
            #expect(form.body.contains(#"type="text" name="sourceURL" value="Omas Kochbuch S. 42""#))
        }
    }

    @Test func heroImageOpensFullScreen() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            let image = try app.images.save(ImageBytes.jpeg, texts: .de)
            let recipe = try await RecipeService(db: app.db, texts: .de).create(RecipeInput(title: "Brot"), by: user, imageFile: image)
            let page = try await browserGet(app, "/recipes/\(try recipe.requireID())", headers: headers)
            #expect(page.body.contains(#"<a class="recipe-hero" href="/images/\#(image)" data-lightbox="" aria-label="\#(Texts.de.openImage)""#))
            #expect(page.body.contains(#"<dialog id="lightbox""#))
            #expect(page.body.contains(#"aria-label="\#(Texts.de.closeImage)""#))
            #expect(page.body.contains("/js/lightbox.js"))
            let noImage = try await fullRecipe(app, by: user)
            let plain = try await browserGet(app, "/recipes/\(try noImage.requireID())", headers: headers)
            #expect(!plain.body.contains("lightbox"))
        }
    }

    @Test func sourceWithBackslashTrickIsRefused() {
        for source in ["http://evil.example\\@good.example", "https://good.example /x", "https://a.example\u{0007}b"] {
            #expect(!RecipeService.isAllowedSource(source), "\(source)")
        }
        #expect(RecipeService.isAllowedSource("https://www.chefkoch.de/rezepte/1/Kipferl.html"))
        #expect(RecipeService.isAllowedSource("Omas Kochbuch: S. 42"))
    }

    @Test func sourceLinkIsSafe() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            let recipe = try await fullRecipe(app, by: user)
            let page = try await browserGet(app, "/recipes/\(try recipe.requireID())", headers: headers)
            #expect(page.body.contains(#"href="https://www.example.org/kuchen""#))
            #expect(page.body.contains(#"href="https://www.example.org/kuchen" target="_blank" rel="noopener noreferrer""#))
            #expect(page.body.contains(">www.example.org<"))
        }
    }

    @Test func wakeLockToggleHiddenByDefaultWithScript() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            let recipe = try await seedRecipe(app, title: "Brot", by: user)
            let page = try await browserGet(app, "/recipes/\(try recipe.requireID())", headers: headers)
            #expect(page.body.contains(#"<label id="wake-lock" class="switch" hidden>"#))
            #expect(page.body.contains("/js/wakelock.js"))
            #expect(page.body.contains(Texts.de.keepScreenOn))
        }
    }

    @Test func ownStarsOnlyAndAllCommentsWithDates() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake, subject: "anna", name: "Anna")
            let anna = try #require(try await User.query(on: app.db).filter(\.$subject == "anna").first())
            let bea = try await createUser(app, subject: "bea", name: "Bea")
            let recipe = try await seedRecipe(app, title: "Brot", by: anna)
            let ratings = RatingService(db: app.db, texts: .de)
            try await ratings.set(recipeID: recipe.requireID(), user: anna, stars: 4)
            try await ratings.set(recipeID: recipe.requireID(), user: bea, stars: 2)
            let comments = CommentService(db: app.db, texts: .de)
            try await comments.add(recipeID: recipe.requireID(), user: bea, text: "Zu trocken", now: Date(timeIntervalSince1970: 1_800_000_000))
            try await comments.add(recipeID: recipe.requireID(), user: anna, text: "Mein Kommentar", now: Date(timeIntervalSince1970: 1_800_086_400))
            let page = try await browserGet(app, "/recipes/\(try recipe.requireID())", headers: headers)
            #expect(page.body.contains(#"value="4" id="star-4" checked"#))
            #expect(!page.body.contains(#"value="2" id="star-2" checked"#))
            #expect(page.body.contains("Mein Kommentar"))
            #expect(page.body.contains("Zu trocken"))
            #expect(page.body.contains(Texts.de.dateTime(Date(timeIntervalSince1970: 1_800_000_000))))
            let mine = try #require(page.body.range(of: "Mein Kommentar"))
            let theirs = try #require(page.body.range(of: "Zu trocken"))
            #expect(mine.lowerBound < theirs.lowerBound)
        }
    }

    @Test func ratingPostReturnsBlockWithSavedNote() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            let recipe = try await seedRecipe(app, title: "Brot", by: user)
            let result = try await browserPost(app, "/recipes/\(try recipe.requireID())/rating", form: ["stars": "5"],
                                               headers: headers.adding(["HX-Request": "true"]))
            #expect(result.status == .ok)
            #expect(result.body.contains(#"id="my-rating""#))
            #expect(result.body.contains(Texts.de.saved))
            #expect(!result.body.contains("<html"))
            #expect(try await RecipeRating.query(on: app.db).first()?.stars == 5)
            _ = try await browserPost(app, "/recipes/\(try recipe.requireID())/rating", form: ["stars": "5", "clear": "1"],
                                      headers: headers.adding(["HX-Request": "true"]))
            #expect(try await RecipeRating.query(on: app.db).count() == 0)
        }
    }

    @Test func commentsCanBeAddedRepeatedlyAndDeleted() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            let recipe = try await seedRecipe(app, title: "Brot", by: user)
            let path = "/recipes/\(try recipe.requireID())/comments"
            let first = try await browserPost(app, path, form: ["text": "Heute"], headers: headers.adding(["HX-Request": "true"]))
            #expect(first.body.contains(#"id="comments""#))
            #expect(first.body.contains(Texts.de.saved))
            _ = try await browserPost(app, path, form: ["text": "Morgen"], headers: headers)
            #expect(try await RecipeComment.query(on: app.db).count() == 2)
            let empty = try await browserPost(app, path, form: ["text": "  "], headers: headers.adding(["HX-Request": "true"]))
            #expect(empty.status == .unprocessableEntity)
            let comment = try #require(try await RecipeComment.query(on: app.db).first())
            _ = try await browserPost(app, "\(path)/\(try comment.requireID())/delete", form: [:], headers: headers.adding(["HX-Request": "true"]))
            #expect(try await RecipeComment.query(on: app.db).count() == 1)
        }
    }

    @Test func savedRecipeShowsNotice() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            let recipe = try await seedRecipe(app, title: "Brot", by: user)
            let saved = try await browserGet(app, "/recipes/\(try recipe.requireID())?saved=1", headers: headers).body
            #expect(saved.contains(#"<p class="toast" role="status">✓ \#(Texts.de.recipeSaved)</p>"#))
            #expect(!saved.contains(#"class="notice""#))
            #expect(!(try await browserGet(app, "/recipes/\(try recipe.requireID())", headers: headers).body.contains(Texts.de.recipeSaved)))
        }
    }

    @Test func ratingWithInvalidStarsIs422() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            let recipe = try await seedRecipe(app, title: "Brot", by: user)
            for bad in ["0", "6", "abc"] {
                let result = try await browserPost(app, "/recipes/\(try recipe.requireID())/rating", form: ["stars": bad],
                                                   headers: headers.adding(["HX-Request": "true"]))
                #expect(result.status == .unprocessableEntity)
            }
        }
    }

    @Test func deleteButtonOnlyForCreatorOrAdmin() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let admin = try await login(app, fake, subject: "admin", name: "Admin")
            let bea = try await login(app, fake, subject: "bea", name: "Bea")
            let carl = try await login(app, fake, subject: "carl", name: "Carl")
            let beaUser = try #require(try await User.query(on: app.db).filter(\.$subject == "bea").first())
            let recipe = try await seedRecipe(app, title: "Brot", by: beaUser)
            let path = "/recipes/\(try recipe.requireID())"
            #expect(try await browserGet(app, path, headers: admin).body.contains("/delete"))
            #expect(try await browserGet(app, path, headers: bea).body.contains("/delete"))
            #expect(!(try await browserGet(app, path, headers: carl).body.contains("/delete")))
        }
    }

    @Test func deleteRedirectsHomeAndRemovesImage() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            let image = try app.images.save(ImageBytes.jpeg, texts: .de)
            let recipe = try await seedRecipe(app, title: "Brot", by: user, imageFile: image)
            let result = try await browserPost(app, "/recipes/\(try recipe.requireID())/delete", form: [:], headers: headers)
            #expect(result.status == .seeOther)
            #expect(result.location == "/")
            #expect(try await Recipe.query(on: app.db).count() == 0)
            #expect(!FileManager.default.fileExists(atPath: try #require(app.images.url(image)).path))
        }
    }

    @Test func htmxDeleteUsesHXRedirect() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            let recipe = try await seedRecipe(app, title: "Brot", by: user)
            try await app.testing().test(.POST, "recipes/\(try recipe.requireID())/delete",
                                         headers: headers.adding(["HX-Request": "true"])) { res async in
                #expect(res.status == .ok)
                #expect(res.headers.first(name: "HX-Redirect") == "/")
            }
        }
    }

    @Test func deleteByOtherUserIs403() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            _ = try await login(app, fake, subject: "admin")
            let other = try await login(app, fake, subject: "other", name: "Other")
            let admin = try #require(try await User.query(on: app.db).filter(\.$subject == "admin").first())
            let recipe = try await seedRecipe(app, title: "Brot", by: admin)
            let result = try await browserPost(app, "/recipes/\(try recipe.requireID())/delete", form: [:], headers: other)
            #expect(result.status == .forbidden)
            #expect(try await Recipe.query(on: app.db).count() == 1)
        }
    }

    @Test func unknownRecipeIs404() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            #expect(try await browserGet(app, "/recipes/\(UUID())", headers: headers).status == .notFound)
            #expect(try await browserGet(app, "/recipes/not-a-uuid", headers: headers).status == .notFound)
        }
    }

    @Test func noAnotherOneButton() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            let first = try await seedRecipe(app, title: "Brot", by: user)
            try await seedRecipe(app, title: "Dal", by: user)
            let body = try await browserGet(app, "/recipes/\(try first.requireID())", headers: headers).body
            #expect(!body.contains("/random?not="))
            #expect(!body.contains(Texts.de.anotherOne))
        }
    }

    @Test func deleteIsNotInTheStickyBar() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            let recipe = try await seedRecipe(app, title: "Brot", by: user)
            try await seedRecipe(app, title: "Dal", by: user)
            let body = try await browserGet(app, "/recipes/\(try recipe.requireID())", headers: headers).body
            let bar = try #require(body.range(of: #"<div class="recipe-bar">"#))
            let barEnd = try #require(body[bar.upperBound...].range(of: "</div>"))
            #expect(!body[bar.upperBound..<barEnd.lowerBound].contains("/delete"))
            #expect(body.contains(#"id="tab-ingredients""#))
            #expect(body.contains(#"id="tab-steps""#))
        }
    }

    @Test func servingsStepperAndScalableAmounts() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            let recipe = try await fullRecipe(app, by: user)
            let body = try await browserGet(app, "/recipes/\(try recipe.requireID())", headers: headers).body
            #expect(body.contains(#"data-base="12""#))
            #expect(body.contains(#"aria-label="\#(Texts.de.moreServings)""#))
            #expect(body.contains(#"<li data-qty="200"><span class="qty">200</span> g Mehl</li>"#))
            #expect(body.contains("/js/servings.js"))
            let plain = try await seedRecipe(app, title: "Salat", ingredients: ["Salz"], by: user)
            let other = try await browserGet(app, "/recipes/\(try plain.requireID())", headers: headers).body
            #expect(!other.contains("data-base="))
            #expect(other.contains("<li>Salz</li>"))
        }
    }
}
