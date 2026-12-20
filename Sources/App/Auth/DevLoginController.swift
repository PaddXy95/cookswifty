import Fluent
import Foundation
import OIDCKit
import Vapor

/// `GET /dev/login`: signs in as `DEV_LOGIN_SUBJECT` without a provider, for local previews. Registered only in the
/// development environment (the Docker image always runs `production`).
struct DevLoginController {
    func register(on app: Application) {
        guard app.environment == .development, let subject = app.appConfig.devLoginSubject else { return }
        app.logger.warning("Development login enabled at /dev/login for subject \(subject). Never use this in production.")
        app.grouped(User.sessionAuthenticator()).get("dev", "login") { req async throws -> Response in
            let user = try await req.accounts.signIn(OIDCIdentity(issuer: "dev", subject: subject, name: "Dev"), now: .now)
            try await req.signInWithNewSession(user)
            return req.redirect(to: "/", redirectType: .normal)
        }
    }
}
