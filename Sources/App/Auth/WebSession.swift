import Crypto
import Fluent
import Foundation
import Vapor

/// A browser session; only the SHA-256 of the cookie value is stored, so a copy of the table cannot sign anyone in.
final class WebSession: Model, @unchecked Sendable {
    static let schema = "web_sessions"
    /// A session unused for 30 days ends; every use extends it.
    static let idleLifetime: TimeInterval = 2_592_000
    /// A signed-in session ends 7 days after sign-in however often it is used, so access the provider withdrew ends
    /// within a week (signing in again is usually silent while the provider session lasts).
    static let maxLifetime: TimeInterval = 604_800
    /// Session data key holding the sign-in time (seconds since 1970).
    static let signedInAtKey = "signedInAt"

    /// Whether a session is still within its limits: used within `idleLifetime` and, when signed in, signed in within
    /// `maxLifetime` (a signed-in session without a sign-in time is over).
    static func isValid(data: SessionData, lastUsedAt: Date, now: Date) -> Bool {
        guard now.timeIntervalSince(lastUsedAt) <= idleLifetime else { return false }
        guard userID(in: data) != nil else { return true }
        guard let signedIn = data[signedInAtKey].flatMap(Double.init) else { return false }
        return now.timeIntervalSince1970 - signedIn <= maxLifetime
    }

    @ID(key: .id) var id: UUID?
    @Field(key: "key_hash") var keyHash: String
    /// The signed-in user (from `data["_UserSession"]`), so all sessions of a user can be ended.
    @OptionalField(key: "user_id") var userID: UUID?
    @Field(key: "data") var data: SessionData
    @Field(key: "last_used_at") var lastUsedAt: Date

    init() {}

    init(keyHash: String, userID: UUID?, data: SessionData, lastUsedAt: Date) {
        self.keyHash = keyHash
        self.userID = userID
        self.data = data
        self.lastUsedAt = lastUsedAt
    }

    /// SHA-256 of a cookie value as lower-case hex.
    /// - Parameter token: The cookie value.
    /// - Returns: 64 hex characters.
    static func hash(_ token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// The user a session belongs to, from the key `SessionAuthenticatable` uses.
    /// - Parameter data: The session data.
    /// - Returns: The user ID, if signed in.
    static func userID(in data: SessionData) -> UUID? {
        data["_UserSession"].flatMap(UUID.init(uuidString:))
    }

    /// Deletes sessions unused for `idleLifetime`.
    /// - Parameters:
    ///   - db: The database.
    ///   - now: The reference time.
    /// - Returns: The number of deleted sessions.
    /// - Throws: Database errors.
    @discardableResult
    static func deleteIdle(on db: any Database, now: Date = .now) async throws -> Int {
        let cutoff = now.addingTimeInterval(-idleLifetime)
        let count = try await query(on: db).filter(\.$lastUsedAt < cutoff).count()
        if count > 0 { try await query(on: db).filter(\.$lastUsedAt < cutoff).delete() }
        return count
    }

    /// Ends every session of a user.
    /// - Parameters:
    ///   - userID: The user.
    ///   - db: The database.
    /// - Throws: Database errors.
    static func deleteAll(for userID: UUID, on db: any Database) async throws {
        try await query(on: db).filter(\.$userID == userID).delete()
    }
}

/// Creates `web_sessions`.
struct CreateWebSession: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(WebSession.schema)
            .id()
            .field("key_hash", .string, .required)
            .field("user_id", .uuid)
            .field("data", .json, .required)
            .field("last_used_at", .datetime, .required)
            .unique(on: "key_hash")
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(WebSession.schema).delete()
    }
}

/// Fluent sessions with hashed keys: the cookie holds 32 random bytes, the database only their SHA-256. Every request
/// extends the session (`last_used_at`); empty sessions are not stored.
struct HashedSessionDriver: AsyncSessionDriver {
    func createSession(_ data: SessionData, for request: Request) async throws -> SessionID {
        var generator = SystemRandomNumberGenerator()
        let id = SessionID(string: Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }).base64EncodedString())
        guard !data.snapshot.isEmpty else { return id }
        try await WebSession(keyHash: WebSession.hash(id.string), userID: WebSession.userID(in: data), data: data,
                             lastUsedAt: .now).create(on: request.db)
        return id
    }

    func readSession(_ sessionID: SessionID, for request: Request) async throws -> SessionData? {
        guard let row = try await WebSession.query(on: request.db)
            .filter(\.$keyHash == WebSession.hash(sessionID.string)).first() else { return nil }
        guard WebSession.isValid(data: row.data, lastUsedAt: row.lastUsedAt, now: .now) else {
            try await row.delete(on: request.db)
            return nil
        }
        return row.data
    }

    func updateSession(_ sessionID: SessionID, to data: SessionData, for request: Request) async throws -> SessionID {
        try await WebSession.query(on: request.db).filter(\.$keyHash == WebSession.hash(sessionID.string))
            .set(\.$data, to: data).set(\.$userID, to: WebSession.userID(in: data)).set(\.$lastUsedAt, to: .now).update()
        return sessionID
    }

    func deleteSession(_ sessionID: SessionID, for request: Request) async throws {
        try await WebSession.query(on: request.db).filter(\.$keyHash == WebSession.hash(sessionID.string)).delete()
    }
}
