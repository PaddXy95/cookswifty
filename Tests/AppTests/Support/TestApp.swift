@testable import App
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
        try await test(app)
    } catch {
        try? await app.asyncShutdown()
        throw error
    }
    try await app.asyncShutdown()
}
