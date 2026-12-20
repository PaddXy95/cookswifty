import Crypto
import Fluent
import Foundation

/// Device tokens of the App API (spec „Datenmodell: api_tokens“): `cs_` + 32 random bytes, only the SHA-256 stored,
/// valid 90 days after the last use.
struct APITokenService {
    let db: any Database
    let texts: Texts

    static let lifetime: TimeInterval = 90 * 86_400
    static let prefix = "cs_"

    /// SHA-256 of a token as lower-case hex.
    static func hash(_ token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Creates a token for a device.
    /// - Returns: The token (shown once) and its record.
    func issue(userID: UUID, name: String, now: Date = .now) async throws -> (token: String, record: APIToken) {
        var generator = SystemRandomNumberGenerator()
        let token = Self.prefix + base64URL(Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }))
        let record = APIToken(userID: userID, name: name, tokenHash: Self.hash(token), createdAt: now)
        try await record.save(on: db)
        return (token, record)
    }

    /// The token's record and user; the last use is written at most once an hour.
    /// - Throws: `unauthorized` for an unknown or expired token or a deleted user.
    func authenticate(_ bearer: String, now: Date = .now) async throws -> (user: User, token: APIToken) {
        guard bearer.hasPrefix(Self.prefix),
              let record = try await APIToken.query(on: db).filter(\.$tokenHash == Self.hash(bearer)).first(),
              now.timeIntervalSince(record.lastUsedAt) <= Self.lifetime,
              let user = try await User.find(record.$user.id, on: db) else { throw APIError.unauthorized(texts) }
        if now.timeIntervalSince(record.lastUsedAt) >= 3_600 {
            // Bookkeeping only: a failed write (busy database) must not reject a valid token.
            record.lastUsedAt = now
            try? await record.save(on: db)
        }
        return (user, record)
    }

    /// A user's devices, newest first.
    func list(userID: UUID) async throws -> [APIToken] {
        try await APIToken.query(on: db).filter(\.$user.$id == userID).sort(\.$createdAt, .descending).all()
    }

    /// Signs out one of the user's devices.
    /// - Throws: `not_found` for an unknown or another user's device.
    func revoke(id: UUID, userID: UUID) async throws {
        guard let record = try await APIToken.find(id, on: db), record.$user.id == userID else { throw APIError.notFound(texts) }
        try await record.delete(on: db)
    }

    /// Signs out the device of a token.
    func revoke(bearer: String) async throws {
        try await APIToken.query(on: db).filter(\.$tokenHash == Self.hash(bearer)).delete()
    }

    /// Signs out all devices of a user.
    func deleteAll(userID: UUID) async throws {
        try await APIToken.query(on: db).filter(\.$user.$id == userID).delete()
    }

    /// Deletes tokens unused for `lifetime`.
    /// - Returns: How many were deleted.
    @discardableResult
    func deleteExpired(now: Date = .now) async throws -> Int {
        let cutoff = now.addingTimeInterval(-Self.lifetime)
        let count = try await APIToken.query(on: db).filter(\.$lastUsedAt < cutoff).count()
        if count > 0 { try await APIToken.query(on: db).filter(\.$lastUsedAt < cutoff).delete() }
        return count
    }
}
