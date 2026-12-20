@testable import App
import Fluent
import OIDCKit
import OIDCKitTesting
import VaporTesting

/// Runs `test` against a fully configured app (in-memory SQLite, `AppConfig.testing`, fake OIDC provider).
/// - Parameters:
///   - config: The configuration.
///   - oidc: The provider stand-in.
///   - test: The test body.
func withTestApp(config: AppConfig = .testing, oidc: FakeOIDCProvider = FakeOIDCProvider(),
                 _ test: (Application) async throws -> Void) async throws {
    let app = try await Application.make(.testing)
    do {
        try await configure(app, config: config, oidcProvider: oidc)
        registerTestRoutes(app)
        try await test(app)
    } catch {
        try? await app.asyncShutdown()
        throw error
    }
    try await app.asyncShutdown()
}

/// Test-only routes: `GET /_test/me` (protected, returns the display name) and `GET /_test/login/:subject?name=`
/// (signs in through `AccountService`, like the OIDC callback does).
func registerTestRoutes(_ app: Application) {
    let sessioned = app.grouped(User.sessionAuthenticator())
    sessioned.grouped(AuthRedirectMiddleware()).get("_test", "me") { req async throws -> String in
        try req.currentUser.displayName
    }
    sessioned.get("_test", "login", ":subject") { req async throws -> String in
        let identity = OIDCIdentity(issuer: "https://id.example.test", subject: try req.parameters.require("subject"),
                                    name: req.query[String.self, at: "name"] ?? "Anna")
        let user = try await req.accounts.signIn(identity, now: .now)
        try await req.signInWithNewSession(user)
        return user.displayName
    }
}
