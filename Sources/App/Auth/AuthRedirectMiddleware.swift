import Foundation
import Vapor

/// Sends visitors without a signed-in user to `/login` (htmx: `HX-Redirect`).
struct AuthRedirectMiddleware: AsyncMiddleware {
    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        guard request.auth.has(User.self) else {
            if request.isHTMX {
                return Response(status: .ok, headers: ["HX-Redirect": "/login"])
            }
            return request.redirect(to: Self.loginPath(returningTo: request), redirectType: .normal)
        }
        return try await next.respond(to: request)
    }

    /// `/login`, with the requested page as `returnTo` for GET requests to anything but the start page and images.
    static func loginPath(returningTo request: Request) -> String {
        guard request.method == .GET else { return "/login" }
        var target = request.url.path
        if let query = request.url.query, !query.isEmpty { target += "?" + query }
        guard target != "/", !target.hasPrefix("/images/"), isSafeReturnTo(target) else { return "/login" }
        return "/login?returnTo=" + formEncodeComponent(target)
    }
}

/// Percent-encodes a value for a URL query (everything except unreserved characters).
/// - Parameter value: The raw value.
/// - Returns: The encoded value.
func formEncodeComponent(_ value: String) -> String {
    value.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn:
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")) ?? value
}
