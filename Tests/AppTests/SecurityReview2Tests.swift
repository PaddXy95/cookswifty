@testable import App
import Fluent
import Foundation
import HTTPTypes
import OIDCKitTesting
import OpenAPIRuntime
import Testing
import Vapor
import VaporTesting

@Suite("SecurityReview2")
struct SecurityReview2Tests {
    // MARK: URL import limits

    @Test func oneURLImportPerPersonAndFewInAll() async {
        let gate = ImportUploadGate(limit: 2)
        let anna = UUID()
        #expect(await gate.enter(anna))
        #expect(!(await gate.enter(anna)))
    }

    @Test func busyURLImportIsRefused() async throws {
        try await withTestApp { app in
            let (token, user) = try await apiToken(app)
            _ = await app.proposalGate.enter(try user.requireID())
            let (status, body) = try await apiSend(app, .POST, "api/v1/import/url", token: token, json: ["url": "https://test.example/x"])
            #expect(status == .tooManyRequests)
            #expect(jsonObject(body)?["code"] as? String == "too_many_requests")
        }
    }

    @Test func pendingImagesHaveAQuota() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var store = ImageStore(directory: directory)
        store.maxPendingFiles = 2
        _ = try store.saveTemporary(ImageBytes.png, texts: .de)
        _ = try store.saveTemporary(ImageBytes.png, texts: .de)
        #expect(throws: (any Error).self) { try store.saveTemporary(ImageBytes.png, texts: .de) }
        store.maxPendingFiles = 100
        store.maxPendingBytes = 100
        #expect(throws: (any Error).self) { try store.saveTemporary(ImageBytes.png, texts: .de) }
    }

    // MARK: API reads nothing without a token

    @Test func bodyIsRefusedWithoutToken() async throws {
        let middleware = BodyLimitMiddleware(texts: .de)
        final class Flag: @unchecked Sendable { var value = false }
        let called = Flag()
        let body = HTTPBody(Data(repeating: 32, count: 1_000))
        await #expect(throws: APIError.unauthorized(.de)) {
            _ = try await middleware.intercept(HTTPRequest(method: .post, scheme: nil, authority: nil, path: "/v1/recipes"),
                                               body: body, metadata: .init(), operationID: "createRecipe") { _, _, _ in
                called.value = true
                return (HTTPResponse(status: .ok), nil)
            }
        }
        #expect(!called.value)
    }

    @Test func tokenExchangeBodyIsSmall() async throws {
        try await withTestApp { app in
            let big = String(repeating: "x", count: 20_000)
            var status = HTTPStatus.ok
            try await app.testing().test(.POST, "api/v1/auth/token", beforeRequest: { req in
                try req.content.encode(["code": big, "codeVerifier": "v", "redirectUri": "x"], as: .json)
            }, afterResponse: { res async in status = res.status })
            #expect(status == .payloadTooLarge)
        }
    }

    // MARK: Headers

    @Test func consentPageAllowsTheAppRedirect() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let challenge = String(repeating: "A", count: 43)
            try await app.testing().test(.GET, "api/authorize?redirect_uri=dev.patmei.cookswifty%3A%2Fauth&state=s&code_challenge=\(challenge)&code_challenge_method=S256&device_name=x",
                                         headers: headers) { res async in
                #expect(res.status == .ok)
                #expect(res.headers.first(name: "Content-Security-Policy")?.contains("form-action 'self' dev.patmei.cookswifty:") == true)
            }
            try await app.testing().test(.GET, "login") { res async in
                #expect(res.headers.first(name: "Content-Security-Policy")?.contains("form-action 'self';") == true)
            }
        }
    }

    @Test func apiResponsesAreNotCached() async throws {
        try await withTestApp { app in
            let (token, _) = try await apiToken(app)
            try await app.testing().test(.GET, "api/v1/me", headers: .bearer(token)) { res async in
                #expect(res.headers.first(name: .cacheControl) == "no-store")
            }
        }
    }

    @Test func sharedImageIsNotPubliclyCached() async throws {
        try await withTestApp { app in
            let user = try await createUser(app)
            let image = try app.images.save(ImageBytes.png, texts: .de)
            let recipe = try await seedRecipe(app, title: "Brot", by: user, imageFile: image)
            let token = try await RecipeService(db: app.db, texts: .de).share(try recipe.requireID())
            try await app.testing().test(.GET, "s/\(token)/image") { res async in
                #expect(res.headers.first(name: .cacheControl)?.hasPrefix("private") == true)
            }
        }
    }

    // MARK: Small hardening

    @Test func deviceNameLosesFormatCharacters() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let challenge = String(repeating: "A", count: 43)
            let name = "iPhone\u{202E}evil".addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
            let page = try await browserGet(app, "/api/authorize?redirect_uri=dev.patmei.cookswifty%3A%2Fauth&state=s&code_challenge=\(challenge)&code_challenge_method=S256&device_name=\(name)",
                                            headers: headers)
            #expect(page.body.contains("iPhoneevil"))
            #expect(!page.body.contains("\u{202E}"))
        }
    }

    @Test func pendingCodesPerPersonAreCapped() async {
        let store = AuthCodeStore()
        let user = UUID()
        var codes: [String] = []
        for _ in 0..<(AuthCodeStore.maxPerUser + 2) { codes.append(await store.issue(userID: user, challenge: "c", deviceName: "x")) }
        #expect(await store.pendingCount(userID: user) == AuthCodeStore.maxPerUser)
        await #expect(throws: APIError.self) {
            try await store.redeem(code: codes[0], verifier: "v", redirectURI: APIAuthorizeController.redirectURI, texts: .de)
        }
    }

    @Test func concurrentSharesGiveOneLink() async throws {
        try await withTestApp { app in
            let user = try await createUser(app)
            let recipe = try await seedRecipe(app, title: "Brot", by: user)
            let service = RecipeService(db: app.db, texts: .de)
            let id = try recipe.requireID()
            async let first = service.share(id)
            async let second = service.share(id)
            let (a, b) = try await (first, second)
            #expect(a == b)
            #expect(try await Recipe.find(id, on: app.db)?.shareToken == a)
        }
    }

    @Test func jobFilenameIsShortened() async throws {
        let jobs = ImportJobs()
        let user = UUID()
        let id = try #require(await jobs.start(userID: user, filename: String(repeating: "f", count: 5_000), now: .now))
        #expect((await jobs.job(id, userID: user, now: .now))?.filename.count ?? 0 <= ImportSummary.maxText + 1)
    }
}
