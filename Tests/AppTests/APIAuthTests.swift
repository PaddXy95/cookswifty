@testable import App
import Crypto
import Fluent
import Foundation
import NIOCore
import OIDCKitTesting
import Testing
import Vapor
import VaporTesting

@Suite("APIAuth")
struct APIAuthTests {
    static let verifier = String(repeating: "v", count: 50)
    static var challenge: String { pkceChallenge(verifier) }

    func authorizePath(redirect: String = APIAuthorizeController.redirectURI, challenge: String = challenge,
                       device: String = "Pats iPhone") -> String {
        var components = URLComponents()
        components.path = "/api/authorize"
        components.queryItems = [URLQueryItem(name: "redirect_uri", value: redirect), URLQueryItem(name: "state", value: "s1"),
                                 URLQueryItem(name: "code_challenge", value: challenge),
                                 URLQueryItem(name: "code_challenge_method", value: "S256"),
                                 URLQueryItem(name: "device_name", value: device)]
        return components.string!
    }

    /// Signs in, confirms the device and returns the one-time code from the app redirect.
    func connect(_ app: Application, _ fake: FakeOIDCProvider) async throws -> String {
        let headers = try await login(app, fake)
        let page = try await browserGet(app, authorizePath(), headers: headers)
        #expect(page.status == .ok)
        #expect(page.body.contains("Pats iPhone"))
        let form = ["redirect_uri": APIAuthorizeController.redirectURI, "state": "s1", "code_challenge": Self.challenge,
                    "code_challenge_method": "S256", "device_name": "Pats iPhone", "decision": "connect"]
        let result = try await browserPost(app, "/api/authorize", form: form, headers: headers)
        #expect(result.status == .seeOther)
        let location = try #require(result.location)
        #expect(location.hasPrefix(APIAuthorizeController.redirectURI + "?"))
        let items = URLComponents(string: location)?.queryItems ?? []
        #expect(items.first { $0.name == "state" }?.value == "s1")
        return try #require(items.first { $0.name == "code" }?.value)
    }

    func exchange(_ app: Application, code: String, verifier: String = verifier,
                  redirect: String = APIAuthorizeController.redirectURI) async throws -> (HTTPStatus, [String: Any]?) {
        var result: (HTTPStatus, [String: Any]?) = (.internalServerError, nil)
        try await app.testing().test(.POST, "api/v1/auth/token", beforeRequest: { req in
            try req.content.encode(["code": code, "codeVerifier": verifier, "redirectUri": redirect], as: .json)
        }, afterResponse: { res async in result = (res.status, jsonObject(res.body)) })
        return result
    }

    func me(_ app: Application, token: String) async throws -> HTTPStatus {
        var status = HTTPStatus.internalServerError
        try await app.testing().test(.GET, "api/v1/me", headers: .bearer(token)) { res async in status = res.status }
        return status
    }

    @Test func fullDeviceLogin() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let code = try await connect(app, fake)
            let (status, body) = try await exchange(app, code: code)
            #expect(status == .ok)
            let token = try #require(body?["token"] as? String)
            #expect(token.hasPrefix("cs_"))
            #expect((body?["device"] as? [String: Any])?["name"] as? String == "Pats iPhone")
            try await app.testing().test(.GET, "api/v1/me", headers: .bearer(token)) { res async in
                #expect(res.status == .ok)
                #expect(jsonObject(res.body)?["displayName"] as? String == "Anna")
            }
        }
    }

    @Test func notSignedInGoesToLogin() async throws {
        try await withTestApp { app in
            let page = try await browserGet(app, authorizePath(), headers: .sameOrigin)
            #expect(page.status == .seeOther)
            #expect(page.location?.hasPrefix("/login?returnTo=%2Fapi%2Fauthorize") == true)
        }
    }

    @Test func foreignRedirectURIRejected() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let page = try await browserGet(app, authorizePath(redirect: "https://evil.example/cb"), headers: headers)
            #expect(page.status == .badRequest)
            #expect(page.location == nil)
            let weak = try await browserGet(app, authorizePath(challenge: "short"), headers: headers)
            #expect(weak.status == .badRequest)
        }
    }

    @Test func wrongVerifierFails() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let code = try await connect(app, fake)
            let (status, body) = try await exchange(app, code: code, verifier: String(repeating: "x", count: 50))
            #expect(status == .badRequest)
            #expect(body?["code"] as? String == "invalid_grant")
        }
    }

    @Test func codeWorksOnce() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let code = try await connect(app, fake)
            #expect(try await exchange(app, code: code).0 == .ok)
            #expect(try await exchange(app, code: code).0 == .badRequest)
        }
    }

    @Test func codeExpiresAfter60s() async throws {
        let store = AuthCodeStore()
        let code = await store.issue(userID: UUID(), challenge: Self.challenge, deviceName: "x", now: Date(timeIntervalSince1970: 0))
        await #expect(throws: APIError.self) {
            try await store.redeem(code: code, verifier: Self.verifier, redirectURI: APIAuthorizeController.redirectURI,
                                   now: Date(timeIntervalSince1970: 61), texts: .de)
        }
    }

    @Test func foreignRedirectOnExchangeFails() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let code = try await connect(app, fake)
            #expect(try await exchange(app, code: code, redirect: "https://evil.example/cb").0 == .badRequest)
        }
    }

    @Test func sessionCookieDoesNotOpenAPI() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            try await app.testing().test(.GET, "api/v1/me", headers: headers) { res async in
                #expect(res.status == .unauthorized)
                #expect(jsonObject(res.body)?["code"] as? String == "unauthorized")
            }
        }
    }

    @Test func authorizePostNeedsOrigin() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            var headers = try await login(app, fake)
            headers.remove(name: .origin)
            let form = ["redirect_uri": APIAuthorizeController.redirectURI, "state": "s1", "code_challenge": Self.challenge,
                        "code_challenge_method": "S256", "device_name": "x", "decision": "connect"]
            #expect(try await browserPost(app, "/api/authorize", form: form, headers: headers).status == .forbidden)
        }
    }

    @Test func denyRedirectsWithError() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let form = ["redirect_uri": APIAuthorizeController.redirectURI, "state": "s1", "code_challenge": Self.challenge,
                        "code_challenge_method": "S256", "device_name": "x", "decision": "cancel"]
            let result = try await browserPost(app, "/api/authorize", form: form, headers: headers)
            #expect(result.location?.contains("error=access_denied") == true)
            #expect(result.location?.contains("code=") == false)
        }
    }

    @Test func onlyHashStored() async throws {
        try await withTestApp { app in
            let (token, _) = try await apiToken(app)
            let row = try #require(try await APIToken.query(on: app.db).first())
            #expect(row.tokenHash != token)
            #expect(row.tokenHash == APITokenService.hash(token))
        }
    }

    @Test func logoutEndsToken() async throws {
        try await withTestApp { app in
            let (token, _) = try await apiToken(app)
            try await app.testing().test(.POST, "api/v1/auth/logout", headers: .bearer(token)) { res async in
                #expect(res.status == .noContent)
            }
            #expect(try await me(app, token: token) == .unauthorized)
        }
    }

    @Test func revokedDeviceIs401AndOthersStay() async throws {
        try await withTestApp { app in
            let (token, user) = try await apiToken(app)
            let (second, _) = try await APITokenService(db: app.db, texts: .de).issue(userID: try user.requireID(), name: "iPad")
            let ipad = try #require(try await APIToken.query(on: app.db).filter(\.$name == "iPad").first())
            try await app.testing().test(.DELETE, "api/v1/me/devices/\(try ipad.requireID())", headers: .bearer(token)) { res async in
                #expect(res.status == .noContent)
            }
            #expect(try await me(app, token: second) == .unauthorized)
            #expect(try await me(app, token: token) == .ok)
        }
    }

    @Test func cannotRevokeOthersDevice() async throws {
        try await withTestApp { app in
            let (token, _) = try await apiToken(app)
            let (_, bea) = try await apiToken(app, subject: "bea", name: "Bea")
            let beaDevice = try #require(try await APIToken.query(on: app.db).filter(\.$user.$id == bea.requireID()).first())
            try await app.testing().test(.DELETE, "api/v1/me/devices/\(try beaDevice.requireID())", headers: .bearer(token)) { res async in
                #expect(res.status == .notFound)
            }
        }
    }

    @Test func devicesListMarksCurrent() async throws {
        try await withTestApp { app in
            let (token, user) = try await apiToken(app)
            _ = try await APITokenService(db: app.db, texts: .de).issue(userID: try user.requireID(), name: "iPad")
            try await app.testing().test(.GET, "api/v1/me/devices", headers: .bearer(token)) { res async in
                let devices = jsonArray(res.body) ?? []
                #expect(devices.count == 2)
                #expect(devices.first { $0["name"] as? String == "Test-iPhone" }?["current"] as? Bool == true)
                #expect(devices.first { $0["name"] as? String == "iPad" }?["current"] as? Bool == false)
            }
        }
    }

    @Test func deletedUserTokenIs401() async throws {
        try await withTestApp { app in
            let (token, user) = try await apiToken(app)
            try await user.delete(on: app.db)
            #expect(try await me(app, token: token) == .unauthorized)
        }
    }

    @Test func forceLogoutEndsTokens() async throws {
        try await withTestApp { app in
            let (token, user) = try await apiToken(app)
            let admin = try await createUser(app, subject: "admin", name: "Admin", isAdmin: true)
            try await AdminUsersService(db: app.db, adminSubjects: [], texts: .de).forceLogout(try user.requireID())
            _ = admin
            #expect(try await me(app, token: token) == .unauthorized)
        }
    }

    @Test func expiredTokensAreRefusedAndDeleted() async throws {
        try await withTestApp { app in
            let (token, _) = try await apiToken(app)
            try await APIToken.query(on: app.db).set(\.$lastUsedAt, to: Date().addingTimeInterval(-91 * 86_400)).update()
            #expect(try await me(app, token: token) == .unauthorized)
            #expect(try await APITokenService(db: app.db, texts: .de).deleteExpired() == 1)
        }
    }
}
