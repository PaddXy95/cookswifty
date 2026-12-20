@testable import App
import Fluent
import Foundation
import NIOCore
import OIDCKitTesting
import Testing
import Vapor
import VaporTesting

/// The multipart body of the recipe form.
struct TestRecipeForm: Content {
    var title: String
    var description: String = ""
    var servings: String = ""
    var prepMinutes: String = ""
    var cookMinutes: String = ""
    var totalMinutes: String = ""
    var sourceURL: String = ""
    var ingredients: String = ""
    var instructions: String = ""
    var image: File? = nil
    var removeImage: String? = nil
    var pendingImage: String? = nil
}

@Suite("RecipeForm")
struct RecipeFormTests {
    /// Posts the form as `multipart/form-data` and returns status, location and body.
    func post(_ app: Application, _ path: String, _ form: TestRecipeForm, headers: HTTPHeaders) async throws -> BrowserResult {
        var result: BrowserResult?
        try await app.testing().test(.POST, path, headers: headers, beforeRequest: { req in
            try req.content.encode(form, as: .formData)
        }, afterResponse: { res async in
            result = BrowserResult(status: res.status, location: res.headers.first(name: .location), body: res.body.string, headers: headers)
        })
        return try #require(result)
    }

    func jpeg(_ name: String = "photo.jpg") -> File {
        File(data: ByteBuffer(bytes: Array(ImageBytes.jpeg)), filename: name)
    }

    @Test func newFormRendersEmpty() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let page = try await browserGet(app, "/recipes/new", headers: headers)
            #expect(page.status == .ok)
            #expect(page.body.contains(#"enctype="multipart/form-data""#))
            #expect(page.body.contains(#"accept="image/jpeg,image/png,image/webp""#))
            #expect(page.body.contains(Texts.de.headingHint))
            #expect(page.body.contains(#"inputmode="numeric""#))
            #expect(page.body.contains(#"id="image-input""#))
            #expect(page.body.contains("/js/form.js"))
        }
    }

    @Test func createWithImage() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            var form = TestRecipeForm(title: "Apfelkuchen")
            form.ingredients = "# Teig\n200 g Mehl"
            form.instructions = "Kneten.\n\nBacken."
            form.prepMinutes = "20"
            form.image = jpeg()
            let result = try await post(app, "/recipes", form, headers: headers)
            #expect(result.status == .seeOther)
            let recipe = try #require(try await Recipe.query(on: app.db).first())
            #expect(result.location == "/recipes/\(try recipe.requireID().uuidString)?saved=1")
            #expect(recipe.ingredients.first == RecipeItem(text: "Teig", isHeading: true))
            #expect(recipe.instructions.count == 2)
            #expect(recipe.prepMinutes == 20)
            let image = try #require(recipe.imageFile)
            #expect(FileManager.default.fileExists(atPath: try #require(app.images.url(image)).path))
        }
    }

    @Test func createWithoutImage() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let result = try await post(app, "/recipes", TestRecipeForm(title: "Brot"), headers: headers)
            #expect(result.status == .seeOther)
            #expect(try await Recipe.query(on: app.db).first()?.imageFile == nil)
        }
    }

    @Test func invalidInputShowsErrorsAndKeepsValues() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            var form = TestRecipeForm(title: "  ")
            form.ingredients = "200 g Mehl"
            form.image = jpeg()
            let result = try await post(app, "/recipes", form, headers: headers)
            #expect(result.status == .unprocessableEntity)
            #expect(result.body.contains(Texts.de.titleRequired))
            #expect(result.body.contains("200 g Mehl</textarea>"))
            #expect(try await Recipe.query(on: app.db).count() == 0)
            #expect(try FileManager.default.contentsOfDirectory(atPath: app.images.directory.path).isEmpty)
        }
    }

    @Test func invalidNumberShowsError() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            var form = TestRecipeForm(title: "Brot")
            form.cookMinutes = "viel"
            let result = try await post(app, "/recipes", form, headers: headers)
            #expect(result.status == .unprocessableEntity)
            #expect(result.body.contains(Texts.de.minutesInvalid))
        }
    }

    @Test func invalidImageShowsError() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            var form = TestRecipeForm(title: "Brot")
            form.image = File(data: ByteBuffer(bytes: Array(ImageBytes.html)), filename: "evil.jpg")
            let result = try await post(app, "/recipes", form, headers: headers)
            #expect(result.status == .unprocessableEntity)
            #expect(result.body.contains(Texts.de.imageInvalid))
            #expect(try FileManager.default.contentsOfDirectory(atPath: app.images.directory.path).isEmpty)
        }
    }

    @Test func editFormShowsTextWithHeadings() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            let input = RecipeInput(title: "Kuchen", ingredients: [RecipeItem(text: "Teig", isHeading: true), RecipeItem(text: "Mehl", isHeading: false)])
            let recipe = try await RecipeService(db: app.db, texts: .de).create(input, by: user, imageFile: nil)
            let page = try await browserGet(app, "/recipes/\(try recipe.requireID())/edit", headers: headers)
            #expect(page.status == .ok)
            #expect(page.body.contains("# Teig\nMehl</textarea>"))
            #expect(page.body.contains(#"value="Kuchen""#))
        }
    }

    @Test func updateReplacesImageAndDeletesOld() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            let old = try app.images.save(ImageBytes.png, texts: .de)
            let recipe = try await seedRecipe(app, title: "Brot", by: user, imageFile: old)
            var form = TestRecipeForm(title: "Brot 2")
            form.image = jpeg()
            let result = try await post(app, "/recipes/\(try recipe.requireID())", form, headers: headers)
            #expect(result.status == .seeOther)
            let updated = try #require(try await Recipe.find(recipe.requireID(), on: app.db))
            #expect(updated.title == "Brot 2")
            #expect(updated.imageFile != old)
            #expect(updated.imageFile?.hasSuffix(".jpg") == true)
            #expect(!FileManager.default.fileExists(atPath: try #require(app.images.url(old)).path))
        }
    }

    @Test func updateWithoutNewImageKeepsIt() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            let old = try app.images.save(ImageBytes.png, texts: .de)
            let recipe = try await seedRecipe(app, title: "Brot", by: user, imageFile: old)
            _ = try await post(app, "/recipes/\(try recipe.requireID())", TestRecipeForm(title: "Brot"), headers: headers)
            #expect(try await Recipe.find(recipe.requireID(), on: app.db)?.imageFile == old)
        }
    }

    @Test func removeImage() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            let old = try app.images.save(ImageBytes.png, texts: .de)
            let recipe = try await seedRecipe(app, title: "Brot", by: user, imageFile: old)
            var form = TestRecipeForm(title: "Brot")
            form.removeImage = "on"
            _ = try await post(app, "/recipes/\(try recipe.requireID())", form, headers: headers)
            #expect(try await Recipe.find(recipe.requireID(), on: app.db)?.imageFile == nil)
            #expect(!FileManager.default.fileExists(atPath: try #require(app.images.url(old)).path))
        }
    }

    @Test func invalidUpdateKeepsOldImage() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            let old = try app.images.save(ImageBytes.png, texts: .de)
            let recipe = try await seedRecipe(app, title: "Brot", by: user, imageFile: old)
            var form = TestRecipeForm(title: "")
            form.image = jpeg()
            let result = try await post(app, "/recipes/\(try recipe.requireID())", form, headers: headers)
            #expect(result.status == .unprocessableEntity)
            #expect(try await Recipe.find(recipe.requireID(), on: app.db)?.imageFile == old)
            #expect(try FileManager.default.contentsOfDirectory(atPath: app.images.directory.path) == [old])
        }
    }

    @Test func postWithoutOriginRejected() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            var headers = try await login(app, fake)
            headers.remove(name: .origin)
            let result = try await post(app, "/recipes", TestRecipeForm(title: "Brot"), headers: headers)
            #expect(result.status == .forbidden)
            #expect(try await Recipe.query(on: app.db).count() == 0)
        }
    }
}
