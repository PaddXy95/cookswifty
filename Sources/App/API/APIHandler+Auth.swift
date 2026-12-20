import Fluent
import CookSwiftyAPI
import Foundation
import Vapor

extension APIHandler {
    /// `POST /api/v1/auth/token`: redeems the one-time code (PKCE) for a device token.
    func createToken(_ input: Operations.createToken.Input) async throws -> Operations.createToken.Output {
        let req = try APIContext.request()
        guard case .json(let body) = input.body else { throw APIError.invalidInput(req.texts.badRequest, status: .badRequest) }
        let (userID, deviceName) = try await req.application.authCodes.redeem(code: body.code, verifier: body.codeVerifier,
                                                                              redirectURI: body.redirectUri, texts: req.texts)
        guard try await User.find(userID, on: req.db) != nil else {
            throw APIError(status: .badRequest, code: "invalid_grant", message: req.texts.apiInvalidGrant)
        }
        let (token, record) = try await APITokenService(db: req.db, texts: req.texts).issue(userID: userID, name: deviceName)
        req.logger.info("Device connected: \(deviceName.logSafe)")
        return .ok(.init(body: .json(.init(token: token, device: try device(record, currentID: record.id)))))
    }

    /// `POST /api/v1/auth/logout`: ends the calling device's token.
    func logout(_ input: Operations.logout.Input) async throws -> Operations.logout.Output {
        let req = try APIContext.request()
        _ = try APIContext.requireUser()
        if let bearer = req.headers.bearerAuthorization?.token {
            try await APITokenService(db: req.db, texts: req.texts).revoke(bearer: bearer)
        }
        return .noContent(.init())
    }

    /// The API form of a device.
    func device(_ record: APIToken, currentID: UUID?) throws -> Components.Schemas.Device {
        .init(id: try record.requireID().uuidString, name: record.name, createdAt: record.createdAt, lastUsedAt: record.lastUsedAt,
              current: record.id == currentID)
    }
}
