import Fluent
import Foundation
import Vapor

/// User administration rules (spec „Accounts und Zugang“): nobody changes their own account here, the last admin stays,
/// `ADMIN_SUBJECTS` stay admins; deleting ends the sessions and the ratings, recipes stay without creator.
struct AdminUsersService {
    let db: any Database
    let adminSubjects: Set<String>
    let texts: Texts
    /// Serializes admin changes, so two admins removing each other cannot both pass the last-admin check.
    var lock = AsyncLock()
    /// Pending device sign-in codes, voided when an account is signed out or deleted.
    var authCodes: AuthCodeStore? = nil

    /// All accounts, admins first, then by name.
    func list() async throws -> [User] {
        try await User.query(on: db).all().sorted {
            if $0.isAdmin != $1.isAdmin { return $0.isAdmin }
            return $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
        }
    }

    /// Grants or revokes admin rights.
    /// - Throws: 404, 409 for the own account, an `ADMIN_SUBJECTS` account or the last admin.
    func setAdmin(_ id: UUID, _ value: Bool, by actor: User) async throws {
        let actorID = actor.id
        try await lock.withLock {
            let user = try await find(id)
            if !value {
                try checkNotSelf(user, actorID)
                try await checkRemovable(user)
            }
            user.isAdmin = value
            try await user.save(on: db)
        }
    }

    /// Ends all sessions of an account.
    func forceLogout(_ id: UUID) async throws {
        _ = try await find(id)
        try await WebSession.deleteAll(for: id, on: db)
        try await APIToken.query(on: db).filter(\.$user.$id == id).delete()
        await authCodes?.revokeAll(userID: id)
    }

    /// Deletes an account with its sessions and ratings; its recipes stay without creator.
    /// - Throws: 404, 409 for the own account, an `ADMIN_SUBJECTS` account or the last admin.
    func delete(_ id: UUID, by actor: User) async throws {
        let actorID = actor.id
        try await lock.withLock {
            let user = try await find(id)
            try checkNotSelf(user, actorID)
            if user.isAdmin { try await checkRemovable(user) }
            try await WebSession.deleteAll(for: id, on: db)
            await authCodes?.revokeAll(userID: id)
            try await user.delete(on: db)
        }
    }

    private func find(_ id: UUID) async throws -> User {
        guard let user = try await User.find(id, on: db) else { throw Abort(.notFound) }
        return user
    }

    private func checkNotSelf(_ user: User, _ actorID: UUID?) throws {
        if user.id == actorID { throw Abort(.conflict, reason: texts.notYourself) }
    }

    private func checkRemovable(_ user: User) async throws {
        if adminSubjects.contains(user.subject) { throw Abort(.conflict, reason: texts.adminBySubject) }
        if user.isAdmin, try await User.query(on: db).filter(\.$isAdmin == true).count() <= 1 {
            throw Abort(.conflict, reason: texts.lastAdmin)
        }
    }
}

extension Request {
    /// User administration for this request.
    var adminUsers: AdminUsersService {
        AdminUsersService(db: db, adminSubjects: application.appConfig.adminSubjects, texts: texts, lock: application.accountLock,
                          authCodes: application.authCodes)
    }
}
