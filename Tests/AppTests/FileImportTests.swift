@testable import App
import Fluent
import Foundation
import NIOCore
import OIDCKitTesting
import Testing
import Vapor
import VaporTesting

struct TestImportForm: Content {
    var file: File?
}

@Suite("FileImport")
struct FileImportTests {
    func mealieZip() throws -> Data {
        var object = try #require(try JSONSerialization.jsonObject(with: try fixture("mealie-camel", "json")) as? [String: Any])
        object["name"] = "Alpha"
        object["slug"] = "a"
        let alpha = try JSONSerialization.data(withJSONObject: object)
        object["name"] = String(repeating: "x", count: 300)
        object["slug"] = "b"
        object["orgURL"] = "https://test.example/b"
        let broken = try JSONSerialization.data(withJSONObject: object)
        return try makeZip([("recipes/a/a.json", alpha), ("recipes/a/images/original.webp", ImageBytes.webp), ("recipes/b/b.json", broken)])
    }

    func upload(_ app: Application, _ data: Data, filename: String, headers: HTTPHeaders) async throws -> BrowserResult {
        var result: BrowserResult?
        try await app.testing().test(.POST, "/recipes/import-file", headers: headers, beforeRequest: { req in
            try req.content.encode(TestImportForm(file: File(data: ByteBuffer(bytes: Array(data)), filename: filename)), as: .formData)
        }, afterResponse: { res async in
            result = BrowserResult(status: res.status, location: res.headers.first(name: .location), body: res.body.string, headers: headers)
        })
        return try #require(result)
    }

    @Test func uploadPageShowsFileField() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let page = try await browserGet(app, "/recipes/new?from=file", headers: headers)
            #expect(page.status == .ok)
            #expect(page.body.contains(#"action="/recipes/import-file""#))
            #expect(page.body.contains(#"accept=".json,.zip,application/json,application/zip""#))
            #expect(page.body.contains("docs/import.md"))
            #expect(page.body.contains(#"data-busy="\#(Texts.de.importBusy)""#))
            #expect(page.body.contains(Texts.de.importBusyHint))
            #expect(page.body.contains("/js/busy.js"))
            #expect(page.body.contains(#"class="active" aria-current="page">\#(Texts.de.fromFile)"#))
        }
    }

    @Test func uploadMealieZipShowsSummary() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let page = try await upload(app, try mealieZip(), filename: "mealie.zip", headers: headers)
            #expect(page.status == .ok)
            let alpha = try #require(try await Recipe.query(on: app.db).filter(\.$title == "Alpha").first())
            #expect(page.body.contains(#"href="/recipes/\#(try alpha.requireID().uuidString)""#))
            #expect(page.body.contains(Texts.de.summaryFailed))
            #expect(page.body.contains(String(repeating: "x", count: 40)))
            #expect(page.body.contains(Texts.de.noteCommentWithoutAccount))
            #expect(page.body.contains("unbekannt"))
        }
    }

    @Test func secondUploadReportsSkipped() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            _ = try await upload(app, try mealieZip(), filename: "mealie.zip", headers: headers)
            let again = try await upload(app, try mealieZip(), filename: "mealie.zip", headers: headers)
            #expect(again.status == .ok)
            #expect(again.body.contains(Texts.de.summarySkipped))
            #expect(try await Recipe.query(on: app.db).count() == 1)
        }
    }

    @Test func unknownFileShowsMessage() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let page = try await upload(app, Data("hallo".utf8), filename: "notes.txt", headers: headers)
            #expect(page.status == .unprocessableEntity)
            #expect(page.body.contains(Texts.de.fileUnknownFormat))
            #expect(page.body.contains(#"action="/recipes/import-file""#))
        }
    }

    @Test func requiresLogin() async throws {
        try await withTestApp { app in
            let page = try await browserGet(app, "/recipes/new?from=file", headers: .sameOrigin)
            #expect(page.status == .seeOther)
            #expect(page.location?.hasPrefix("/login") == true)
        }
    }

    @Test func postWithoutOriginRejected() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            var headers = try await login(app, fake)
            headers.remove(name: .origin)
            let page = try await upload(app, try mealieZip(), filename: "mealie.zip", headers: headers)
            #expect(page.status == .forbidden)
            #expect(try await Recipe.query(on: app.db).count() == 0)
        }
    }
}
