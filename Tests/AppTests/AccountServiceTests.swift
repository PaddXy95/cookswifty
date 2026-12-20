@testable import App
import Fluent
import Foundation
import OIDCKit
import Testing
import VaporTesting

@Suite("AccountService")
struct AccountServiceTests {
    func identity(_ subject: String, name: String? = "Anna", issuer: String = "https://id.example.test") -> OIDCIdentity {
        OIDCIdentity(issuer: issuer, subject: subject, preferredUsername: "user-\(subject)", email: "\(subject)@example.org", name: name)
    }

    func service(_ app: Application) -> AccountService {
        AccountService(db: app.db, adminSubjects: app.appConfig.adminSubjects, lock: app.accountLock)
    }

    @Test func firstAccountBecomesAdmin() async throws {
        try await withTestApp { app in
            let user = try await service(app).signIn(identity("a"), now: .now)
            #expect(user.isAdmin)
            #expect(user.displayName == "Anna")
            #expect(user.username == "user-a")
        }
    }

    @Test func secondAccountIsNoAdmin() async throws {
        try await withTestApp { app in
            _ = try await service(app).signIn(identity("a"), now: .now)
            let notAdmin = try await service(app).signIn(identity("b"), now: .now)
            #expect(!notAdmin.isAdmin)
        }
    }

    @Test func adminSubjectsDecideInsteadOfFirstLogin() async throws {
        var config = AppConfig.testing
        config.adminSubjects = ["boss"]
        try await withTestApp(config: config) { app in
            let notAdmin = try await service(app).signIn(identity("anna"), now: .now)
            #expect(!notAdmin.isAdmin)
            #expect(try await service(app).signIn(identity("boss"), now: .now).isAdmin)
        }
    }

    @Test func adminSubjectRegainsAdminOnLogin() async throws {
        var config = AppConfig.testing
        config.adminSubjects = ["boss"]
        try await withTestApp(config: config) { app in
            let boss = try await service(app).signIn(identity("boss"), now: .now)
            boss.isAdmin = false
            try await boss.save(on: app.db)
            #expect(try await service(app).signIn(identity("boss"), now: .now).isAdmin)
        }
    }

    @Test func knownAccountUpdatesNameAndLastLogin() async throws {
        try await withTestApp { app in
            let first = try await service(app).signIn(identity("a"), now: Date(timeIntervalSince1970: 1_000))
            let later = Date(timeIntervalSince1970: 2_000)
            let again = try await service(app).signIn(identity("a", name: "Anna B."), now: later)
            #expect(again.id == first.id)
            #expect(again.displayName == "Anna B.")
            #expect(again.lastLoginAt == later)
            #expect(try await User.query(on: app.db).count() == 1)
        }
    }

    @Test func sameSubjectOtherIssuerIsAnotherAccount() async throws {
        try await withTestApp { app in
            let one = try await service(app).signIn(identity("a"), now: .now)
            let two = try await service(app).signIn(identity("a", issuer: "https://other.example"), now: .now)
            #expect(one.id != two.id)
        }
    }

    @Test func displayNameFallsBackAndIsCleaned() {
        #expect(AccountService.displayName(for: OIDCIdentity(issuer: "i", subject: "s", name: "A\u{0007}nna\u{200B}")) == "Anna")
        #expect(AccountService.displayName(for: OIDCIdentity(issuer: "i", subject: "s", email: "a@example.org")) == "a@example.org")
        #expect(AccountService.displayName(for: OIDCIdentity(issuer: "i", subject: "s", preferredUsername: "anna", name: "  ")) == "anna")
        #expect(AccountService.displayName(for: OIDCIdentity(issuer: "i", subject: "s-1")) == "s-1")
        #expect(AccountService.displayName(for: OIDCIdentity(issuer: "i", subject: "s", name: String(repeating: "x", count: 100))).count == 80)
    }

    @Test func concurrentFirstLoginsMakeOneAdmin() async throws {
        try await withTestApp { app in
            let accounts = service(app)
            try await withThrowingTaskGroup(of: Void.self) { group in
                for index in 0..<10 {
                    group.addTask { _ = try await accounts.signIn(identity("user-\(index)"), now: .now) }
                }
                try await group.waitForAll()
            }
            #expect(try await User.query(on: app.db).filter(\.$isAdmin == true).count() == 1)
            #expect(try await User.query(on: app.db).count() == 10)
        }
    }
}
