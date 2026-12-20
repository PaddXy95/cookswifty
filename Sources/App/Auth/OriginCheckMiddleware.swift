import OIDCKit
import Vapor

/// CSRF protection for the web UI: a state-changing request must come from `PUBLIC_URL`'s origin; without an `Origin`
/// header only htmx requests are accepted.
struct OriginCheckMiddleware: AsyncMiddleware {
    /// The normalized origin of `PUBLIC_URL`.
    let allowedOrigin: String

    /// Creates the check.
    /// - Parameter allowedOrigin: The origin of `PUBLIC_URL`.
    init(allowedOrigin: String) {
        self.allowedOrigin = normalizedOrigin(allowedOrigin)
    }

    /// Lets GET and HEAD through and checks the origin of everything else.
    /// - Parameters:
    ///   - request: The incoming request.
    ///   - next: The rest of the responder chain.
    /// - Returns: The response of `next`.
    /// - Throws: `Abort(.forbidden)` for a foreign or missing origin.
    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        // The App API only accepts bearer tokens, never cookies, so a foreign site cannot act through it.
        if request.isAPIRequest { return try await next.respond(to: request) }
        if request.method == .GET || request.method == .HEAD {
            return try await next.respond(to: request)
        }
        if let origin = request.headers.first(name: .origin) {
            guard normalizedOrigin(origin) == allowedOrigin else {
                throw Abort(.forbidden, reason: request.texts.originRejected)
            }
        } else if !request.isHTMX {
            throw Abort(.forbidden, reason: request.texts.originMissing)
        }
        return try await next.respond(to: request)
    }
}
