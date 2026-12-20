import Fluent
import Foundation
import Vapor

/// Per-request state of an App API call (set by `APIContextMiddleware`, read by the handlers).
struct APIRequestState: Sendable {
    let request: Request
    let user: User?
    /// The device token of the request, if valid.
    let tokenID: UUID?
}

/// Task-local access to the current App API request and its user, for the generated handlers that only receive their
/// operation input.
enum APIContext {
    @TaskLocal static var current: APIRequestState?

    /// The Vapor request of the current API call.
    static func request() throws -> Request {
        guard let current else { throw APIError(status: .internalServerError, code: "internal", message: "Internal error.") }
        return current.request
    }

    /// The user of the request's bearer token.
    /// - Throws: `unauthorized` without a valid token.
    static func requireUser() throws -> User {
        let request = try request()
        guard let user = current?.user else { throw APIError.unauthorized(request.texts) }
        return user
    }

    /// The token's user, who must be an admin.
    /// - Throws: `unauthorized`, `forbidden` for others.
    static func requireAdmin() throws -> User {
        let user = try requireUser()
        guard user.isAdmin else { throw APIError.forbidden(try request().texts) }
        return user
    }
}
