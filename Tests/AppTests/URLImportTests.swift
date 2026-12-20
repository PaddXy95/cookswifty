@testable import App
import Fluent
import Foundation
import NIOCore
import OIDCKitTesting
import Testing
import Vapor
import VaporTesting

@Suite("URLImport")
struct URLImportTests {
    /// A fetcher whose page and image answers come from the fixtures.
    func fakeWeb(_ app: Application) throws -> (FakeResolver, FakeGetter) {
        let resolver = FakeResolver()
        let getter = FakeGetter()
        getter.set("https://test.example/apfelkuchen", html: String(decoding: try fixture("schema-sections", "html"), as: UTF8.self))
        getter.set("https://test.example/a-large.jpg", headers: ["content-type": "image/jpeg"], body: ImageBytes.jpeg)
        getter.set("https://test.example/nothing", html: "<html><body>Kein Rezept</body></html>")
        app.fetcher = SafeFetcher(resolver: resolver, getter: getter)
        return (resolver, getter)
    }

    func pending(_ app: Application) throws -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: app.images.pendingDirectory.path)) ?? []
    }

    func importURL(_ app: Application, _ url: String, headers: HTTPHeaders) async throws -> BrowserResult {
        try await browserPost(app, "/recipes/import-url", form: ["url": url], headers: headers)
    }

    @Test func tabsOnNewRecipePage() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let manual = try await browserGet(app, "/recipes/new", headers: headers)
            #expect(manual.body.contains(#"href="/recipes/new?from=url""#))
            #expect(manual.body.contains(#"href="/recipes/new?from=file""#))
            #expect(manual.body.contains(Texts.de.fromURL))
            let byURL = try await browserGet(app, "/recipes/new?from=url", headers: headers)
            #expect(byURL.body.contains(#"action="/recipes/import-url""#))
            #expect(byURL.body.contains(#"name="url""#))
            #expect(byURL.body.contains(#"type="text" name="url""#))
            #expect(byURL.body.contains(#"data-busy="\#(Texts.de.loadBusy)""#))
            #expect(byURL.body.contains("/js/busy.js"))
            #expect(!byURL.body.contains(#"name="ingredients""#))
            let recipe = try await RecipeService(db: app.db, texts: .de).create(RecipeInput(title: "Tee"), by: try #require(try await User.query(on: app.db).first()), imageFile: nil)
            let edit = try await browserGet(app, "/recipes/\(try recipe.requireID().uuidString)/edit", headers: headers)
            #expect(!edit.body.contains("?from=url"))
        }
    }

    @Test func urlFormPrefillsRecipe() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            _ = try fakeWeb(app)
            let headers = try await login(app, fake)
            let page = try await importURL(app, "https://test.example/apfelkuchen", headers: headers)
            #expect(page.status == .ok)
            #expect(page.body.contains(#"value="Apfelkuchen""#))
            #expect(page.body.contains("# Teig"))
            #expect(page.body.contains("200 g Mehl"))
            #expect(page.body.contains(#"value="https://test.example/apfelkuchen""#))
            #expect(page.body.contains(Texts.de.checkAndSave))
            let files = try pending(app)
            #expect(files.count == 1)
            #expect(page.body.contains(#"name="pendingImage" value="\#(files[0])""#))
            #expect(page.body.contains("/images/pending/\(files[0])"))
            #expect(try await Recipe.query(on: app.db).count() == 0)
        }
    }

    @Test func addressWithoutSchemeGetsHTTPS() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            _ = try fakeWeb(app)
            let headers = try await login(app, fake)
            let page = try await importURL(app, "  test.example/apfelkuchen ", headers: headers)
            #expect(page.status == .ok)
            #expect(page.body.contains(#"value="Apfelkuchen""#))
        }
    }

    @Test func savingClaimsPendingImage() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            _ = try fakeWeb(app)
            let headers = try await login(app, fake)
            _ = try await importURL(app, "https://test.example/apfelkuchen", headers: headers)
            let name = try #require(try pending(app).first)
            var form = TestRecipeForm(title: "Apfelkuchen")
            form.pendingImage = name
            let result = try await postForm(app, form, headers: headers)
            #expect(result.status == .seeOther)
            let recipe = try #require(try await Recipe.query(on: app.db).first())
            #expect(recipe.imageFile == name)
            #expect(FileManager.default.fileExists(atPath: try #require(app.images.url(name)).path))
            #expect(try pending(app).isEmpty)
        }
    }

    @Test func pageWithoutRecipeShowsMessage() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            _ = try fakeWeb(app)
            let headers = try await login(app, fake)
            let page = try await importURL(app, "https://test.example/nothing", headers: headers)
            #expect(page.status == .unprocessableEntity)
            #expect(page.body.contains(Texts.de.noRecipeFound))
            #expect(page.body.contains(#"value="https://test.example/nothing""#))
        }
    }

    @Test func localAddressRejected() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let (resolver, getter) = try fakeWeb(app)
            resolver.set("localhost", ["127.0.0.1"])
            let headers = try await login(app, fake)
            let page = try await importURL(app, "http://localhost:8080/admin", headers: headers)
            #expect(page.status == .unprocessableEntity)
            #expect(page.body.contains(Texts.de.addressNotAllowed))
            #expect(getter.requests.isEmpty)
            let invalid = try await importURL(app, "file:///etc/passwd", headers: headers)
            #expect(invalid.body.contains(Texts.de.addressInvalid))
        }
    }

    @Test func duplicateSourceShowsHint() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            _ = try fakeWeb(app)
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            let existing = try await RecipeService(db: app.db, texts: .de)
                .create(RecipeInput(title: "Omas Apfelkuchen", sourceURL: "https://test.example/apfelkuchen"), by: user, imageFile: nil)
            let page = try await importURL(app, "https://test.example/apfelkuchen", headers: headers)
            #expect(page.status == .ok)
            #expect(page.body.contains(Texts.de.recipeExists))
            #expect(page.body.contains(#"href="/recipes/\#(try existing.requireID().uuidString)""#))
        }
    }

    @Test func pendingImagesExpire() async throws {
        try await withTestApp { app in
            let store = app.images
            let old = try store.saveTemporary(ImageBytes.png, texts: .de)
            let fresh = try store.saveTemporary(ImageBytes.png, texts: .de)
            try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-7_200)],
                                                  ofItemAtPath: store.pendingDirectory.appendingPathComponent(old).path)
            #expect(store.deleteTemporary(olderThan: 3_600, now: .now) == 1)
            #expect(try pending(app) == [fresh])
        }
    }

    @Test func foreignPendingNameIgnored() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            #expect(app.images.claimTemporary("../x") == nil)
            #expect(app.images.claimTemporary("\(UUID().uuidString.lowercased()).jpg") == nil)
            let headers = try await login(app, fake)
            var form = TestRecipeForm(title: "Tee")
            form.pendingImage = "../../token.key"
            let result = try await postForm(app, form, headers: headers)
            #expect(result.status == .seeOther)
            #expect(try await Recipe.query(on: app.db).first()?.imageFile == nil)
        }
    }

    func postForm(_ app: Application, _ form: TestRecipeForm, headers: HTTPHeaders) async throws -> BrowserResult {
        var result: BrowserResult?
        try await app.testing().test(.POST, "/recipes", headers: headers, beforeRequest: { req in
            try req.content.encode(form, as: .formData)
        }, afterResponse: { res async in
            result = BrowserResult(status: res.status, location: res.headers.first(name: .location), body: res.body.string, headers: headers)
        })
        return try #require(result)
    }
}
