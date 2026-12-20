import Fluent
import Foundation
import OIDCKit
import Vapor

/// Turns a verified identity into an account (spec „Accounts und Zugang“): whoever the provider lets through gets an
/// account; the very first account is admin unless `ADMIN_SUBJECTS` is set, whose subjects are always admins.
struct AccountService {
    let db: any Database
    let adminSubjects: Set<String>
    /// Serializes find-or-create, so two first sign-ins cannot both become admin.
    let lock: AsyncLock
    var logger = Logger(label: "cookswifty.accounts")

    /// Finds or creates the account of an identity and records the sign-in.
    /// - Parameters:
    ///   - identity: The verified identity.
    ///   - now: The sign-in time.
    /// - Returns: The account.
    /// - Throws: Database errors.
    func signIn(_ identity: OIDCIdentity, now: Date) async throws -> User {
        let db = self.db
        let adminSubjects = self.adminSubjects
        let name = Self.displayName(for: identity)
        let isAdminSubject = adminSubjects.contains(identity.subject)
        let logger = self.logger
        return try await lock.withLock {
            if let user = try await User.query(on: db).filter(\.$issuer == identity.issuer)
                .filter(\.$subject == identity.subject).first() {
                user.displayName = name
                user.username = identity.preferredUsername
                user.lastLoginAt = now
                if isAdminSubject && !user.isAdmin {
                    user.isAdmin = true
                    logger.notice("Admin rights restored for \(name) (sub \(identity.subject)) through ADMIN_SUBJECTS")
                }
                try await user.save(on: db)
                logger.info("Signed in: \(name)")
                return user
            }
            let firstAccount = try await User.query(on: db).count() == 0
            let isAdmin = isAdminSubject || (adminSubjects.isEmpty && firstAccount)
            let user = User(issuer: identity.issuer, subject: identity.subject, displayName: name,
                            username: identity.preferredUsername, isAdmin: isAdmin, lastLoginAt: now)
            try await user.create(on: db)
            logger.info("New account: \(name) (sub \(identity.subject))\(isAdmin ? " – admin" : "")")
            return user
        }
    }

    /// The display name: the first non-empty of `name`, `preferred_username`, `email`, `sub`, without control and format
    /// characters, trimmed, at most 80 characters.
    /// - Parameter identity: The identity.
    /// - Returns: The cleaned name.
    static func displayName(for identity: OIDCIdentity) -> String {
        for candidate in [identity.name, identity.preferredUsername, identity.email, identity.subject] {
            guard let candidate else { continue }
            let scalars = candidate.unicodeScalars.filter { ![.control, .format].contains($0.properties.generalCategory) }
            let cleaned = String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty { return String(cleaned.prefix(80)) }
        }
        return String(identity.subject.prefix(80))
    }
}

extension Application {
    private struct AccountLockKey: StorageKey { typealias Value = AsyncLock }

    /// The lock around account creation.
    var accountLock: AsyncLock {
        if let lock = storage[AccountLockKey.self] { return lock }
        let lock = AsyncLock()
        storage[AccountLockKey.self] = lock
        return lock
    }
}

extension Request {
    /// Account rules for this request.
    var accounts: AccountService {
        AccountService(db: db, adminSubjects: application.appConfig.adminSubjects, lock: application.accountLock, logger: logger)
    }
}
