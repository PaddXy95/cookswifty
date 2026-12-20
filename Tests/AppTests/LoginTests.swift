@testable import App
import Fluent
import Foundation
import OIDCKit
import OIDCKitTesting
import Testing
import VaporTesting

@Suite("Login")
struct LoginTests {
    @Test func loginPageShowsProviderButton() async throws {
        try await withTestApp { app in
            let page = try await browserGet(app, "/login", headers: .sameOrigin)
            #expect(page.status == .ok)
            #expect(page.body.contains(Texts.de.loginWith("SSO")))
            #expect(page.body.contains(#"href="/auth/start""#))
        }
    }

    @Test func signedInLoginPageGoesHome() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let page = try await browserGet(app, "/login", headers: headers)
            #expect(page.status == .seeOther)
            #expect(page.location == "/")
        }
    }

    @Test func fullLoginCreatesAccountAndSession() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake, name: "Bea")
            let me = try await browserGet(app, "/_test/me", headers: headers)
            #expect(me.status == .ok)
            #expect(me.body == "Bea")
            #expect(try await User.query(on: app.db).count() == 1)
        }
    }

    @Test func callbackWithWrongStateFails() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let started = try await browserGet(app, "/auth/start", headers: .sameOrigin)
            let result = try await browserGet(app, "/auth/callback?code=c&state=wrong", headers: started.headers)
            #expect(result.status == .badRequest)
            #expect(result.body.contains(Texts.de.loginExpired))
            #expect(try await User.query(on: app.db).count() == 0)
        }
    }

    @Test func replayedCallbackFails() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let started = try await browserGet(app, "/auth/start", headers: .sameOrigin)
            let path = "/auth/callback?code=c&state=\(fake.lastState ?? "")"
            let first = try await browserGet(app, path, headers: started.headers)
            #expect(first.status == .seeOther)
            let second = try await browserGet(app, path, headers: started.headers)
            #expect(second.status == .badRequest)
        }
    }

    @Test func accessDeniedShowsMessage() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let started = try await browserGet(app, "/auth/start", headers: .sameOrigin)
            let result = try await browserGet(app, "/auth/callback?error=access_denied&state=\(fake.lastState ?? "")",
                                              headers: started.headers)
            #expect(result.status == .forbidden)
            #expect(result.body.contains(Texts.de.loginDenied("SSO")))
        }
    }

    @Test func unreachableProviderIs503() async throws {
        let fake = FakeOIDCProvider()
        fake.error = .unreachable
        try await withTestApp(oidc: fake) { app in
            let result = try await oidcFlow(app, fake)
            #expect(result.status == .serviceUnavailable)
            #expect(result.body.contains(Texts.de.providerUnreachable("SSO")))
        }
    }

    @Test func unreachableProviderAtStartIs503() async throws {
        let fake = FakeOIDCProvider()
        fake.startError = .unreachable
        try await withTestApp(oidc: fake) { app in
            let result = try await browserGet(app, "/auth/start", headers: .sameOrigin)
            #expect(result.status == .serviceUnavailable)
        }
    }

    @Test func misconfiguredProviderIs500() async throws {
        let fake = FakeOIDCProvider()
        fake.error = .misconfigured(logReason: "wrong issuer")
        try await withTestApp(oidc: fake) { app in
            let result = try await oidcFlow(app, fake)
            #expect(result.status == .internalServerError)
            #expect(result.body.contains(Texts.de.providerMisconfigured("SSO")))
            #expect(!result.body.contains("wrong issuer"))
        }
    }

    @Test func failedValidationIs400() async throws {
        let fake = FakeOIDCProvider()
        fake.error = .failed(logReason: "bad nonce")
        try await withTestApp(oidc: fake) { app in
            let result = try await oidcFlow(app, fake)
            #expect(result.status == .badRequest)
            #expect(result.body.contains(Texts.de.loginFailed("SSO")))
        }
    }

    @Test func returnToOnlyAcceptsLocalPaths() async throws {
        #expect(isSafeReturnTo("/recipes/x"))
        #expect(isSafeReturnTo("/api/authorize?client=app"))
        for bad in ["//evil.example", "https://evil.example", "/\\evil", "/a\r\nSet-Cookie:x", "recipes", ""] {
            #expect(!isSafeReturnTo(bad))
        }
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let good = try await oidcFlow(app, fake, start: "/auth/start?returnTo=%2Frecipes%2Fx")
            #expect(good.location == "/recipes/x")
            let bad = try await oidcFlow(app, fake, start: "/auth/start?returnTo=%2F%2Fevil.example")
            #expect(bad.location == "/")
        }
    }

    @Test func logoutEndsSession() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let out = try await browserPost(app, "/logout", form: [:], headers: headers)
            #expect(out.status == .seeOther)
            #expect(out.location == "/login")
            let me = try await browserGet(app, "/_test/me", headers: headers)
            #expect(me.status == .seeOther)
        }
    }

    @Test func startRedirectsToCanonicalAddress() async throws {
        try await withTestApp { app in
            let result = try await browserGet(app, "/auth/start?returnTo=%2Fx", headers: ["Host": "127.0.0.1:8080"])
            #expect(result.status == .seeOther)
            #expect(result.location == "http://localhost:8080/auth/start?returnTo=%2Fx&c=1")
            let looped = try await browserGet(app, "/auth/start?c=1", headers: ["Host": "127.0.0.1:8080"])
            #expect(looped.location?.hasPrefix("https://id.example.test/authorize") == true)
        }
    }

    @Test func devLoginOnlyInDevelopment() async throws {
        var config = AppConfig.testing
        config.devLoginSubject = "dev"
        try await withTestApp(config: config) { app in
            let result = try await browserGet(app, "/dev/login", headers: .sameOrigin)
            #expect(result.status == .notFound)
        }
    }

    @Test func newSessionOnLogin() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let first = try await login(app, fake)
            let second = try await login(app, fake)
            #expect(first.first(name: .cookie) != second.first(name: .cookie))
        }
    }

    @Test func flowCookieIsScopedToAuth() async throws {
        try await withTestApp { app in
            try await app.testing().test(.GET, "auth/start", headers: .sameOrigin) { res async in
                let cookie = res.headers.setCookie?["cookswifty_oidc"]
                #expect(cookie?.path == "/auth")
                #expect(cookie?.isHTTPOnly == true)
            }
        }
    }

    @Test func expiredSessionReturnsToTheRequestedPage() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let redirect = try await browserGet(app, "/recipes/abc?x=1", headers: .sameOrigin)
            #expect(redirect.location == "/login?returnTo=%2Frecipes%2Fabc%3Fx%3D1")
            let page = try await browserGet(app, "/login?returnTo=%2Frecipes%2Fabc", headers: .sameOrigin)
            #expect(page.body.contains(#"href="/auth/start?returnTo=%2Frecipes%2Fabc""#))
            let unsafe = try await browserGet(app, "/login?returnTo=%2F%2Fevil.example", headers: .sameOrigin)
            #expect(unsafe.body.contains(#"href="/auth/start""#))
            let home = try await browserGet(app, "/", headers: .sameOrigin)
            #expect(home.location == "/login")
        }
    }

    @Test func devLoginOnlyListensOnLoopback() {
        var config = AppConfig.testing
        config.host = "0.0.0.0"
        config.devLoginSubject = "dev"
        #expect(DevLoginController.listenHost(environment: .development, config: config) == "127.0.0.1")
        #expect(DevLoginController.listenHost(environment: .production, config: config) == "0.0.0.0")
        config.devLoginSubject = nil
        #expect(DevLoginController.listenHost(environment: .development, config: config) == "0.0.0.0")
    }

    @Test func devLoginNeedsALocalPublicURL() {
        var config = AppConfig.testing
        config.devLoginSubject = "dev"
        #expect(DevLoginController.isAllowed(environment: .development, config: config))
        #expect(!DevLoginController.isAllowed(environment: .production, config: config))
        config.publicURL = URL(string: "https://recipes.example.org")!
        #expect(!DevLoginController.isAllowed(environment: .development, config: config))
        config.publicURL = URL(string: "http://127.0.0.1:8090")!
        #expect(DevLoginController.isAllowed(environment: .development, config: config))
        config.devLoginSubject = nil
        #expect(!DevLoginController.isAllowed(environment: .development, config: config))
    }
}
