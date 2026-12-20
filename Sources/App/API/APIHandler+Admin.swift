import CookSwiftyAPI
import Fluent
import Foundation
import Vapor

extension APIHandler {
    /// `GET /api/v1/admin/users`.
    func listUsers(_ input: Operations.listUsers.Input) async throws -> Operations.listUsers.Output {
        _ = try APIContext.requireAdmin()
        let req = try APIContext.request()
        return .ok(.init(body: .json(try await req.adminUsers.list().map(Self.adminUser))))
    }

    /// `PUT /api/v1/admin/users/{id}/admin`.
    func setUserAdmin(_ input: Operations.setUserAdmin.Input) async throws -> Operations.setUserAdmin.Output {
        let admin = try APIContext.requireAdmin()
        let req = try APIContext.request()
        guard case .json(let body) = input.body else { throw APIError.invalidInput(req.texts.badRequest, status: .badRequest) }
        let id = try Self.userID(input.path.id, texts: req.texts)
        try await req.adminUsers.setAdmin(id, body.isAdmin, by: admin)
        guard let user = try await User.find(id, on: req.db) else { throw APIError.notFound(req.texts) }
        req.logger.notice("\(admin.displayName) \(body.isAdmin ? "made" : "revoked admin for") \(user.displayName)\(body.isAdmin ? " an admin" : "") (app)")
        return .ok(.init(body: .json(try Self.adminUser(user))))
    }

    /// `POST /api/v1/admin/users/{id}/logout`.
    func forceLogoutUser(_ input: Operations.forceLogoutUser.Input) async throws -> Operations.forceLogoutUser.Output {
        let admin = try APIContext.requireAdmin()
        let req = try APIContext.request()
        try await req.adminUsers.forceLogout(try Self.userID(input.path.id, texts: req.texts))
        req.logger.notice("\(admin.displayName) signed out an account on all devices (app)")
        return .noContent(.init())
    }

    /// `DELETE /api/v1/admin/users/{id}`.
    func deleteUser(_ input: Operations.deleteUser.Input) async throws -> Operations.deleteUser.Output {
        let admin = try APIContext.requireAdmin()
        let req = try APIContext.request()
        try await req.adminUsers.delete(try Self.userID(input.path.id, texts: req.texts), by: admin)
        req.logger.notice("\(admin.displayName) deleted an account (app)")
        return .noContent(.init())
    }

    static func userID(_ raw: String, texts: Texts) throws -> UUID {
        guard let id = UUID(uuidString: raw) else { throw APIError.notFound(texts) }
        return id
    }

    static func adminUser(_ user: User) throws -> Components.Schemas.AdminUser {
        .init(id: try user.requireID().uuidString, displayName: user.displayName, subject: user.subject, isAdmin: user.isAdmin,
              createdAt: user.createdAt, lastLoginAt: user.lastLoginAt)
    }
}
