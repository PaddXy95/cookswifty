@testable import App
import Fluent
import Foundation
import HTTPTypes
import OpenAPIRuntime
import SQLKit
import Testing
import Vapor
import VaporTesting

@Suite("APIReviewFixes")
struct APIReviewFixTests {
    @Test func databaseErrorIsNotUnauthorized() async throws {
        try await withTestApp { app in
            let (token, _) = try await apiToken(app)
            try await (app.db as! any SQLDatabase).raw("ALTER TABLE users RENAME TO users_gone").run()
            let (status, body) = try await apiSend(app, .GET, "api/v1/me", token: token)
            #expect(status != .unauthorized)
            #expect(jsonObject(body)?["code"] as? String == "internal")
            try await (app.db as! any SQLDatabase).raw("ALTER TABLE users_gone RENAME TO users").run()
        }
    }

    @Test func bodyOfUnknownLengthIsCapped() async throws {
        let middleware = BodyLimitMiddleware(texts: .de)
        let chunks = [ArraySlice([UInt8](repeating: 1, count: 700_000)), ArraySlice([UInt8](repeating: 1, count: 700_000))]
        let stream = AsyncStream<ArraySlice<UInt8>> { continuation in
            for chunk in chunks { continuation.yield(chunk) }
            continuation.finish()
        }
        let body = HTTPBody(stream, length: .unknown, iterationBehavior: .single)
        await #expect(throws: APIError.tooLarge(.de)) {
            _ = try await middleware.intercept(HTTPRequest(method: .post, scheme: nil, authority: nil, path: "/v1/auth/token"),
                                               body: body, metadata: .init(), operationID: "createToken") { _, body, _ in
                _ = try await Data(collecting: try #require(body), upTo: 10 * 1_024 * 1_024)
                return (HTTPResponse(status: .ok), nil)
            }
        }
    }

    @Test func importIsRefusedWhenAllUploadSlotsAreTaken() async throws {
        try await withTestApp { app in
            let (token, _) = try await apiToken(app)
            _ = await app.importUploadGate.enter(UUID())
            _ = await app.importUploadGate.enter(UUID())
            let (status, body) = try await apiSend(app, .POST, "api/v1/import/file?filename=a.zip", token: token, bytes: Data("x".utf8))
            #expect(status == .tooManyRequests)
            #expect(jsonObject(body)?["message"] as? String == Texts.de.importServerBusy)
        }
    }

    @Test func uploadReleasesItsSlot() async throws {
        try await withTestApp { app in
            let (token, _) = try await apiToken(app)
            #expect(try await apiSend(app, .POST, "api/v1/import/file?filename=a.txt", token: token, bytes: Data("x".utf8)).status
                    == .accepted)
            #expect(await app.importUploadGate.enter(try #require(try await User.query(on: app.db).first()).requireID()))
        }
    }

    @Test func forceLogoutVoidsPendingCodes() async throws {
        try await withTestApp { app in
            let (_, user) = try await apiToken(app)
            let verifier = String(repeating: "v", count: 50)
            let code = await app.authCodes.issue(userID: try user.requireID(), challenge: pkceChallenge(verifier), deviceName: "x")
            try await AdminUsersService(db: app.db, adminSubjects: [], texts: .de, authCodes: app.authCodes).forceLogout(try user.requireID())
            await #expect(throws: APIError.self) {
                try await app.authCodes.redeem(code: code, verifier: verifier, redirectURI: APIAuthorizeController.redirectURI, texts: .de)
            }
        }
    }

    @Test func codeOfDeletedUserIsInvalidGrant() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, subject: "gone", name: "Weg")
            let verifier = String(repeating: "v", count: 50)
            let code = await app.authCodes.issue(userID: try user.requireID(), challenge: pkceChallenge(verifier), deviceName: "x")
            try await user.delete(on: app.db)
            var result: (HTTPStatus, String?) = (.ok, nil)
            try await app.testing().test(.POST, "api/v1/auth/token", beforeRequest: { req in
                try req.content.encode(["code": code, "codeVerifier": verifier, "redirectUri": APIAuthorizeController.redirectURI], as: .json)
            }, afterResponse: { res async in result = (res.status, jsonObject(res.body)?["code"] as? String) })
            #expect(result.0 == .badRequest)
            #expect(result.1 == "invalid_grant")
        }
    }
}
