import Fluent
import Foundation
import OIDCKit
import Vapor

/// `GET /dev/login`: signs in as `DEV_LOGIN_SUBJECT` without a provider, for local previews. Registered only in the
/// development environment (the Docker image always runs `production`).
struct DevLoginController {
    /// Whether the development login may be registered: development environment, `DEV_LOGIN_SUBJECT` set and
    /// `PUBLIC_URL` on this machine (`localhost`, `127.0.0.1`, `::1`), so a production compose file that runs plain
    /// `serve` (Vapor's default environment is development) can never open it.
    static func isAllowed(environment: Environment, config: AppConfig) -> Bool {
        guard environment == .development, config.devLoginSubject != nil else { return false }
        return ["localhost", "127.0.0.1", "::1", "[::1]"].contains(config.publicURL.host ?? "")
    }

    /// The address the server listens on: with the development login enabled only `127.0.0.1`, so nobody else on the
    /// network can sign in through it; otherwise `HOST`.
    static func listenHost(environment: Environment, config: AppConfig) -> String {
        isAllowed(environment: environment, config: config) ? "127.0.0.1" : config.host
    }

    func register(on app: Application) {
        guard Self.isAllowed(environment: app.environment, config: app.appConfig),
              let subject = app.appConfig.devLoginSubject else { return }
        app.logger.warning("Development login enabled at /dev/login for subject \(subject). Never use this in production.")
        app.grouped(User.sessionAuthenticator()).get("dev", "login") { req async throws -> Response in
            let user = try await req.accounts.signIn(OIDCIdentity(issuer: "dev", subject: subject, name: "Dev"), now: .now)
            try await req.signInWithNewSession(user)
            return req.redirect(to: "/", redirectType: .normal)
        }
    }
}
