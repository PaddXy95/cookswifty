import Fluent
import Vapor

/// Resolves the bearer token (session cookies never count) and makes the request available to the handlers.
///
/// A missing, unknown or expired token does not fail here: only operations that call `APIContext.requireUser()`
/// reject the request, so public ones (version, token exchange) still work.
struct APIContextMiddleware: AsyncMiddleware {
    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        var user: User?
        var tokenID: UUID?
        if let bearer = request.headers.bearerAuthorization?.token {
            do {
                let found = try await APITokenService(db: request.db, texts: request.texts).authenticate(bearer)
                user = found.user
                tokenID = found.token.id
                // Shared code (services using `req.currentUser`) sees the token's user; nothing goes into a session.
                request.auth.login(found.user)
            } catch is APIError {
                // Unknown or expired token: operations that need a user answer 401. Other errors (database) are
                // thrown, so a valid token is never reported as invalid.
            }
        }
        let state = APIRequestState(request: request, user: user, tokenID: tokenID)
        return try await APIContext.$current.withValue(state) {
            try await next.respond(to: request)
        }
    }
}
