@testable import App
import Elementary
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

    /// Polls the import's status until it is done and returns its last fragment.
    func finished(_ app: Application, _ location: String?, headers: HTTPHeaders) async throws -> String {
        let path = try #require(location)
        for _ in 0..<200 {
            let status = try await browserGet(app, "\(path)/status", headers: headers)
            if !status.body.contains("hx-trigger") { return status.body }
            try await Task.sleep(for: .milliseconds(25))
        }
        Issue.record("import did not finish")
        return ""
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
            #expect(page.body.contains(#"data-upload="\#(Texts.de.importUploading)""#))
            #expect(page.body.contains(#"class="active" aria-current="page">\#(Texts.de.fromFile)"#))
        }
    }

    @Test func uploadRunsInBackgroundWithProgressPage() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let started = try await upload(app, try mealieZip(), filename: "mealie.zip", headers: headers)
            #expect(started.status == .seeOther)
            let location = try #require(started.location)
            #expect(location.hasPrefix("/imports/"))
            let page = try await browserGet(app, location, headers: headers)
            #expect(page.status == .ok)
            #expect(page.body.contains(#"id="import-status""#))
            let summary = try await finished(app, location, headers: headers)
            let alpha = try #require(try await Recipe.query(on: app.db).filter(\.$title == "Alpha").first())
            #expect(summary.contains(#"href="/recipes/\#(try alpha.requireID().uuidString)""#))
            #expect(summary.contains(Texts.de.summaryFailed))
            #expect(summary.contains(Texts.de.noteCommentWithoutAccount))
            let done = try await browserGet(app, location, headers: headers)
            #expect(done.body.contains(Texts.de.summaryTitle))
        }
    }

    @Test func runningStatusShowsProgressAndPolls() {
        let job = ImportJob(id: UUID(), userID: UUID(), filename: "x.zip", state: .running(ImportProgress(done: 3, total: 10)), startedAt: .now)
        let html = ImportJobStatus(job: job, texts: .de).render()
        #expect(html.contains(#"hx-get="/imports/\#(job.id.uuidString)/status""#))
        #expect(html.contains(#"<progress value="3" max="10""#))
        #expect(html.contains(Texts.de.importProgress(3, 10)))
        #expect(html.contains(Texts.de.importClosable))
    }

    @Test func secondUploadReportsSkipped() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let first = try await upload(app, try mealieZip(), filename: "mealie.zip", headers: headers)
            _ = try await finished(app, first.location, headers: headers)
            let again = try await upload(app, try mealieZip(), filename: "mealie.zip", headers: headers)
            let summary = try await finished(app, again.location, headers: headers)
            #expect(summary.contains(Texts.de.summarySkipped))
            #expect(try await Recipe.query(on: app.db).count() == 1)
        }
    }

    @Test func unknownFileShowsMessage() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let started = try await upload(app, Data("hallo".utf8), filename: "notes.txt", headers: headers)
            let status = try await finished(app, started.location, headers: headers)
            #expect(status.contains(Texts.de.fileUnknownFormat))
            #expect(status.contains(#"href="/recipes/new?from=file""#))
        }
    }

    @Test func otherUserCannotSeeImport() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let anna = try await login(app, fake)
            let started = try await upload(app, try mealieZip(), filename: "mealie.zip", headers: anna)
            let location = try #require(started.location)
            _ = try await finished(app, location, headers: anna)
            let bea = try await login(app, fake, subject: "bea", name: "Bea")
            #expect(try await browserGet(app, location, headers: bea).status == .notFound)
            #expect(try await browserGet(app, "\(location)/status", headers: bea).status == .notFound)
        }
    }

    @Test func uploadPageLinksLatestImport() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let started = try await upload(app, try mealieZip(), filename: "mealie.zip", headers: headers)
            _ = try await finished(app, started.location, headers: headers)
            let page = try await browserGet(app, "/recipes/new?from=file", headers: headers)
            #expect(page.body.contains(#"href="\#(try #require(started.location))""#))
            #expect(page.body.contains("mealie.zip"))
        }
    }

    @Test func oneImportPerUserAtATime() async {
        let jobs = ImportJobs()
        let user = UUID()
        let first = await jobs.start(userID: user, filename: "a.zip", now: .now)
        #expect(first != nil)
        #expect(await jobs.start(userID: user, filename: "b.zip", now: .now) == nil)
        #expect(await jobs.start(userID: UUID(), filename: "c.zip", now: .now) != nil)
        await jobs.update(try! #require(first), .finished(ImportSummary()), now: .now)
        #expect(await jobs.start(userID: user, filename: "b.zip", now: .now) != nil)
    }

    @Test func onlyTheLastThreeFinishedJobsAreKept() async throws {
        let jobs = ImportJobs()
        let user = UUID()
        var ids: [UUID] = []
        for index in 0..<5 {
            let id = try #require(await jobs.start(userID: user, filename: "\(index).zip", now: Date(timeIntervalSince1970: Double(index))))
            await jobs.update(id, .finished(ImportSummary()), now: Date(timeIntervalSince1970: Double(index)))
            ids.append(id)
        }
        #expect(await jobs.job(ids[0], userID: user, now: Date(timeIntervalSince1970: 10)) == nil)
        #expect(await jobs.job(ids[1], userID: user, now: Date(timeIntervalSince1970: 10)) == nil)
        #expect(await jobs.job(ids[4], userID: user, now: Date(timeIntervalSince1970: 10)) != nil)
    }

    @Test func uploadGateAllowsOnePerUserAndTwoInAll() async {
        let gate = ImportUploadGate(limit: 2)
        let anna = UUID(), bea = UUID(), carl = UUID()
        #expect(await gate.enter(anna))
        #expect(!(await gate.enter(anna)))
        #expect(await gate.enter(bea))
        #expect(!(await gate.enter(carl)))
        await gate.leave(anna)
        #expect(await gate.enter(carl))
    }

    @Test func uploadWhileImportRunsIsRefusedBeforeReadingIt() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            _ = await app.importJobs.start(userID: try user.requireID(), filename: "running.zip", now: .now)
            let refused = try await upload(app, try mealieZip(), filename: "mealie.zip", headers: headers)
            #expect(refused.status == .tooManyRequests)
            #expect(refused.body.contains(Texts.de.importAlreadyRunning))
        }
    }

    @Test func finishedJobsExpireAfterADay() async throws {
        let jobs = ImportJobs()
        let user = UUID()
        let id = try #require(await jobs.start(userID: user, filename: "a.zip", now: Date(timeIntervalSince1970: 0)))
        await jobs.update(id, .finished(ImportSummary()), now: Date(timeIntervalSince1970: 0))
        #expect(await jobs.job(id, userID: user, now: Date(timeIntervalSince1970: 3_600)) != nil)
        #expect(await jobs.job(id, userID: user, now: Date(timeIntervalSince1970: 90_000)) == nil)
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
