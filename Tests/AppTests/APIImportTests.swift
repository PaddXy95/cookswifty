@testable import App
import Fluent
import Foundation
import Testing
import Vapor
import VaporTesting

@Suite("APIImport")
struct APIImportTests {
    func fakeWeb(_ app: Application) throws -> FakeResolver {
        let resolver = FakeResolver()
        let getter = FakeGetter()
        getter.set("https://test.example/apfelkuchen", html: String(decoding: try fixture("schema-sections", "html"), as: UTF8.self))
        getter.set("https://test.example/a-large.jpg", headers: ["content-type": "image/jpeg"], body: ImageBytes.jpeg)
        getter.set("https://test.example/nothing", html: "<html>nichts</html>")
        app.fetcher = SafeFetcher(resolver: resolver, getter: getter)
        return resolver
    }

    @Test func urlProposalPrefillsWithoutCreating() async throws {
        try await withTestApp { app in
            _ = try fakeWeb(app)
            let (token, _) = try await apiToken(app)
            let (status, body) = try await apiSend(app, .POST, "api/v1/import/url", token: token, json: ["url": "test.example/apfelkuchen"])
            #expect(status == .ok)
            let proposal = try #require(jsonObject(body))
            let recipe = try #require(proposal["recipe"] as? [String: Any])
            #expect(recipe["title"] as? String == "Apfelkuchen")
            #expect((recipe["instructions"] as? [[String: Any]])?.first?["isHeading"] as? Bool == true)
            #expect(proposal["pendingImage"] as? String != nil)
            #expect(try await Recipe.query(on: app.db).count() == 0)
        }
    }

    @Test func proposalThenCreateClaimsImage() async throws {
        try await withTestApp { app in
            _ = try fakeWeb(app)
            let (token, _) = try await apiToken(app)
            let (_, body) = try await apiSend(app, .POST, "api/v1/import/url", token: token, json: ["url": "https://test.example/apfelkuchen"])
            let proposal = try #require(jsonObject(body))
            var recipe = try #require(proposal["recipe"] as? [String: Any])
            recipe["pendingImage"] = proposal["pendingImage"]
            #expect(try await apiSend(app, .POST, "api/v1/recipes", token: token, json: recipe).status == .created)
            #expect(try await Recipe.query(on: app.db).first()?.imageFile == proposal["pendingImage"] as? String)
            let (_, again) = try await apiSend(app, .POST, "api/v1/import/url", token: token, json: ["url": "https://test.example/apfelkuchen"])
            #expect((jsonObject(again)?["duplicate"] as? [String: Any])?["title"] as? String == "Apfelkuchen")
        }
    }

    @Test func urlErrorsHaveCodes() async throws {
        try await withTestApp { app in
            let resolver = try fakeWeb(app)
            resolver.set("localhost", ["127.0.0.1"])
            let (token, _) = try await apiToken(app)
            for (url, code) in [("http://localhost/x", "address_not_allowed"), ("https://test.example/nothing", "no_recipe_found"),
                                ("ftp://test.example/x", "address_invalid")] {
                let (status, body) = try await apiSend(app, .POST, "api/v1/import/url", token: token, json: ["url": url])
                #expect(status == .unprocessableEntity, "\(url)")
                #expect(jsonObject(body)?["code"] as? String == code, "\(url)")
            }
        }
    }

    func mealieZip() throws -> Data {
        var object = try #require(try JSONSerialization.jsonObject(with: try fixture("mealie-camel", "json")) as? [String: Any])
        object["name"] = "Alpha"
        object["slug"] = "a"
        return try makeZip([("recipes/a/a.json", try JSONSerialization.data(withJSONObject: object))])
    }

    func waitForJob(_ app: Application, _ id: String, token: String) async throws -> [String: Any] {
        for _ in 0..<200 {
            let (_, body) = try await apiSend(app, .GET, "api/v1/import/jobs/\(id)", token: token)
            let job = try #require(jsonObject(body))
            if job["status"] as? String == "finished" || job["status"] as? String == "failed" { return job }
            try await Task.sleep(for: .milliseconds(25))
        }
        Issue.record("job did not finish")
        return [:]
    }

    @Test func fileImportRunsAndReports() async throws {
        try await withTestApp { app in
            let (token, _) = try await apiToken(app)
            let (status, body) = try await apiSend(app, .POST, "api/v1/import/file?filename=mealie.zip", token: token, bytes: try mealieZip())
            #expect(status == .accepted)
            let id = try #require(jsonObject(body)?["id"] as? String)
            let job = try await waitForJob(app, id, token: token)
            #expect(job["status"] as? String == "finished")
            let summary = try #require(job["summary"] as? [String: Any])
            #expect((summary["created"] as? [[String: Any]])?.first?["title"] as? String == "Alpha")
            let notes = summary["notes"] as? [[String: Any]] ?? []
            #expect(notes.contains { $0["kind"] as? String == "comment_without_account" })
        }
    }

    @Test func unreadableFileFails() async throws {
        try await withTestApp { app in
            let (token, _) = try await apiToken(app)
            let (_, body) = try await apiSend(app, .POST, "api/v1/import/file?filename=x.txt", token: token, bytes: Data("hallo".utf8))
            let job = try await waitForJob(app, try #require(jsonObject(body)?["id"] as? String), token: token)
            #expect(job["status"] as? String == "failed")
            #expect(job["message"] as? String == Texts.de.fileUnknownFormat)
        }
    }

    @Test func fileImportWhileRunning429() async throws {
        try await withTestApp { app in
            let (token, user) = try await apiToken(app)
            _ = await app.importJobs.start(userID: try user.requireID(), filename: "running.zip", now: .now)
            let (status, body) = try await apiSend(app, .POST, "api/v1/import/file?filename=b.zip", token: token, bytes: try mealieZip())
            #expect(status == .tooManyRequests)
            #expect(jsonObject(body)?["code"] as? String == "too_many_requests")
        }
    }

    @Test func othersJob404() async throws {
        try await withTestApp { app in
            let (token, _) = try await apiToken(app)
            let bea = try await createUser(app, subject: "bea", name: "Bea")
            let id = try #require(await app.importJobs.start(userID: try bea.requireID(), filename: "b.zip", now: .now))
            #expect(try await apiSend(app, .GET, "api/v1/import/jobs/\(id)", token: token).status == .notFound)
        }
    }
}
