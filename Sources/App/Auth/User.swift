import Fluent
import Foundation
import Vapor

/// An account, identified by the provider's issuer and subject (spec „Datenmodell“).
final class User: Model, @unchecked Sendable {
    static let schema = "users"

    @ID(key: .id) var id: UUID?
    @Field(key: "oidc_issuer") var issuer: String
    @Field(key: "oidc_subject") var subject: String
    /// From `name`, `preferred_username`, `email` or `sub`; updated on every sign-in.
    @Field(key: "display_name") var displayName: String
    /// `preferred_username`, used to match Mealie comments on import.
    @OptionalField(key: "username") var username: String?
    @Field(key: "is_admin") var isAdmin: Bool
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?
    @OptionalField(key: "last_login_at") var lastLoginAt: Date?

    init() {}

    /// Creates an account.
    /// - Parameters:
    ///   - issuer: The provider's issuer.
    ///   - subject: The provider's `sub`.
    ///   - displayName: The cleaned display name.
    ///   - username: The preferred username, if any.
    ///   - isAdmin: Whether the account is an admin.
    ///   - lastLoginAt: The time of the sign-in that created it.
    init(issuer: String, subject: String, displayName: String, username: String?, isAdmin: Bool, lastLoginAt: Date? = nil) {
        self.issuer = issuer
        self.subject = subject
        self.displayName = displayName
        self.username = username
        self.isAdmin = isAdmin
        self.lastLoginAt = lastLoginAt
    }
}

extension User: ModelSessionAuthenticatable {}

/// Creates `users`.
struct CreateUser: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(User.schema)
            .id()
            .field("oidc_issuer", .string, .required)
            .field("oidc_subject", .string, .required)
            .field("display_name", .string, .required)
            .field("username", .string)
            .field("is_admin", .bool, .required)
            .field("created_at", .datetime)
            .field("last_login_at", .datetime)
            .unique(on: "oidc_issuer", "oidc_subject")
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(User.schema).delete()
    }
}

extension Request {
    /// The signed-in user's display name for log lines ("unknown" without one).
    var actorName: String { (try? currentUser.displayName) ?? "unknown" }

    /// The signed-in user; throws 401 on unprotected routes without one.
    var currentUser: User {
        get throws { try auth.require(User.self) }
    }

    /// Navigation context for a page; the dice is hidden while the collection is empty.
    /// - Parameters:
    ///   - item: The page.
    ///   - query: The list page's search, carried to the dice.
    /// - Returns: Name, admin flag, active entry and dice target.
    /// - Throws: 401 without a signed-in user, database errors.
    func nav(_ item: NavItem, query: String? = nil) async throws -> NavContext {
        let user = try currentUser
        var random: String?
        if try await Recipe.query(on: db).count() > 0 {
            random = "/random"
            if let query, !query.isEmpty {
                random! += "?q=" + formEncodeComponent(query)
            }
        }
        return NavContext(displayName: user.displayName, isAdmin: user.isAdmin, active: item, randomPath: random)
    }
}
