import Vapor

/// Sends visitors without a signed-in user to `/login` (htmx: `HX-Redirect`).
struct AuthRedirectMiddleware: AsyncMiddleware {
    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        guard request.auth.has(User.self) else {
            if request.isHTMX {
                return Response(status: .ok, headers: ["HX-Redirect": "/login"])
            }
            return request.redirect(to: "/login", redirectType: .normal)
        }
        return try await next.respond(to: request)
    }
}
