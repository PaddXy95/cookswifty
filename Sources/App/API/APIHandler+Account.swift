import Fluent
import CookSwiftyAPI
import Foundation
import Vapor

extension APIHandler {
    /// `GET /api/v1/me`.
    func getMe(_ input: Operations.getMe.Input) async throws -> Operations.getMe.Output {
        let user = try APIContext.requireUser()
        return .ok(.init(body: .json(.init(id: try user.requireID().uuidString, displayName: user.displayName, username: user.username,
                                           subject: user.subject, isAdmin: user.isAdmin))))
    }

    /// `GET /api/v1/me/devices`.
    func listDevices(_ input: Operations.listDevices.Input) async throws -> Operations.listDevices.Output {
        let user = try APIContext.requireUser()
        let req = try APIContext.request()
        let records = try await APITokenService(db: req.db, texts: req.texts).list(userID: try user.requireID())
        let current = APIContext.current?.tokenID
        return .ok(.init(body: .json(try records.map { try device($0, currentID: current) })))
    }

    /// `DELETE /api/v1/me/devices/{id}`: another person's device → 404.
    func revokeDevice(_ input: Operations.revokeDevice.Input) async throws -> Operations.revokeDevice.Output {
        let user = try APIContext.requireUser()
        let req = try APIContext.request()
        guard let id = UUID(uuidString: input.path.id) else { throw APIError.notFound(req.texts) }
        try await APITokenService(db: req.db, texts: req.texts).revoke(id: id, userID: try user.requireID())
        return .noContent(.init())
    }
}
