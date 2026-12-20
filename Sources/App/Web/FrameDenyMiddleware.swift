import Vapor

/// No page may be shown inside a frame (clickjacking). `SameSite=Lax` alone does not cover same-site hosts, e.g. another
/// service on the same IP with a different port or under the same home domain.
struct FrameDenyMiddleware: AsyncMiddleware {
    /// Only own scripts, styles, images (and `blob:` for the photo preview); style attributes stay allowed, since the
    /// pages use a few. No plugins, no `<base>`, forms only to this site, no framing.
    static let contentSecurityPolicy = "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' blob:; "
        + "object-src 'none'; base-uri 'none'; form-action 'self'; frame-ancestors 'none'"

    /// Passes the request on and adds `X-Frame-Options: DENY` and `Content-Security-Policy: frame-ancestors 'none'` to the
    /// response.
    /// - Parameters:
    ///   - request: The incoming request.
    ///   - next: The rest of the responder chain.
    /// - Returns: The response of `next` with both headers set (replacing existing values).
    /// - Throws: Whatever `next` throws; in practice nothing, since `HTMLErrorMiddleware` (registered after this one)
    ///   turns errors into responses, which then get the headers too.
    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        let response = try await next.respond(to: request)
        response.headers.replaceOrAdd(name: "X-Frame-Options", value: "DENY")
        // The consent page's form leads to the app's own address scheme; browsers check form-action on that redirect.
        let policy = request.url.path == "/api/authorize"
            ? Self.contentSecurityPolicy.replacingOccurrences(of: "form-action 'self'", with: "form-action 'self' \(APIAuthorizeController.redirectScheme)")
            : Self.contentSecurityPolicy
        response.headers.replaceOrAdd(name: "Content-Security-Policy", value: policy)
        response.headers.replaceOrAdd(name: "X-Content-Type-Options", value: "nosniff")
        response.headers.replaceOrAdd(name: "Referrer-Policy", value: "same-origin")
        // Pages may show personal data: not kept in caches or the back/forward cache after sign-out.
        let isHTML = response.headers.contentType?.type == "text" && response.headers.contentType?.subType == "html"
        if (isHTML || request.isAPIRequest), response.headers.first(name: .cacheControl) == nil {
            response.headers.replaceOrAdd(name: .cacheControl, value: "no-store")
        }
        return response
    }
}
