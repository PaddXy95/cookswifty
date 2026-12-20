import Vapor

/// Makes the request available to the handlers; Task 2 adds the bearer token lookup (session cookies never count).
struct APIContextMiddleware: AsyncMiddleware {
    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        let state = APIRequestState(request: request, user: nil)
        return try await APIContext.$current.withValue(state) {
            try await next.respond(to: request)
        }
    }
}
