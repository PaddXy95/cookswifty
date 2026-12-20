@testable import App
import Fluent
import Foundation
import OIDCKitTesting
import Testing
import Vapor
import VaporTesting

@Suite("AccountAndAdmin")
struct AdminUsersTests {
    func user(_ app: Application, _ subject: String) async throws -> User {
        try #require(try await User.query(on: app.db).filter(\.$subject == subject).first())
    }

    @Test func accountShowsNameAndSubject() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake, subject: "sub-xyz", name: "Anna")
            let page = try await browserGet(app, "/account", headers: headers)
            #expect(page.status == .ok)
            #expect(page.body.contains("Anna"))
            #expect(page.body.contains("<code>sub-xyz</code>"))
            #expect(page.body.contains("https://id.example.test"))
        }
    }

    @Test func nonAdminGets403() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            _ = try await login(app, fake, subject: "admin")
            let other = try await login(app, fake, subject: "other", name: "Bea")
            #expect(try await browserGet(app, "/admin/users", headers: other).status == .forbidden)
            let target = try await user(app, "admin")
            let result = try await browserPost(app, "/admin/users/\(try target.requireID())/admin", form: ["value": "false"],
                                               headers: other.adding(["HX-Request": "true"]))
            #expect(result.status == .forbidden)
        }
    }

    @Test func listShowsUsersWithLastLogin() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let admin = try await login(app, fake, subject: "admin", name: "Admin")
            _ = try await login(app, fake, subject: "bea", name: "Bea")
            let page = try await browserGet(app, "/admin/users", headers: admin)
            #expect(page.status == .ok)
            #expect(page.body.contains("Bea"))
            #expect(page.body.contains("<code>bea</code>"))
            #expect(page.body.contains(#"id="users""#))
        }
    }

    @Test func makeAndRevokeAdmin() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let admin = try await login(app, fake, subject: "admin")
            _ = try await login(app, fake, subject: "bea", name: "Bea")
            let bea = try await user(app, "bea")
            let path = "/admin/users/\(try bea.requireID())/admin"
            let made = try await browserPost(app, path, form: ["value": "true"], headers: admin.adding(["HX-Request": "true"]))
            #expect(made.status == .ok)
            #expect(made.body.contains(#"id="users""#))
            #expect(try await user(app, "bea").isAdmin)
            _ = try await browserPost(app, path, form: ["value": "false"], headers: admin.adding(["HX-Request": "true"]))
            #expect(!(try await user(app, "bea").isAdmin))
        }
    }

    @Test func cannotRevokeOrDeleteSelf() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let admin = try await login(app, fake, subject: "admin")
            let me = try await user(app, "admin")
            let revoke = try await browserPost(app, "/admin/users/\(try me.requireID())/admin", form: ["value": "false"],
                                               headers: admin.adding(["HX-Request": "true"]))
            #expect(revoke.status == .conflict)
            #expect(revoke.body.contains(Texts.de.notYourself))
            let delete = try await browserPost(app, "/admin/users/\(try me.requireID())/delete", form: [:],
                                               headers: admin.adding(["HX-Request": "true"]))
            #expect(delete.status == .conflict)
            #expect(try await user(app, "admin").isAdmin)
        }
    }

    @Test func lastAdminProtected() async throws {
        try await withTestApp { app in
            let admin = try await createUser(app, subject: "admin", isAdmin: true)
            let other = try await createUser(app, subject: "other", isAdmin: true)
            let service = AdminUsersService(db: app.db, adminSubjects: [], texts: .de)
            try await service.setAdmin(try admin.requireID(), false, by: other)
            do {
                try await service.delete(try other.requireID(), by: admin)
                Issue.record("expected 409")
            } catch let error as any AbortError {
                #expect(error.status == .conflict)
                #expect(error.reason == Texts.de.lastAdmin)
            }
            let fresh = try await createUser(app, subject: "x", isAdmin: false)
            _ = fresh
            #expect(try await User.query(on: app.db).filter(\.$isAdmin == true).count() == 1)
        }
    }

    @Test func lastAdminCannotLoseRightsEvenViaAnotherAdminRace() async throws {
        try await withTestApp { app in
            let a = try await createUser(app, subject: "a", isAdmin: true)
            let b = try await createUser(app, subject: "b", isAdmin: true)
            let service = AdminUsersService(db: app.db, adminSubjects: [], texts: .de)
            try await service.setAdmin(try b.requireID(), false, by: a)
            b.isAdmin = false
            a.isAdmin = true
            do {
                try await service.setAdmin(try a.requireID(), false, by: b)
                Issue.record("expected refusal")
            } catch let error as any AbortError {
                #expect([.forbidden, .conflict].contains(error.status))
            }
            #expect(try await User.query(on: app.db).filter(\.$isAdmin == true).count() == 1)
        }
    }

    @Test func adminSubjectProtected() async throws {
        var config = AppConfig.testing
        config.adminSubjects = ["boss"]
        let fake = FakeOIDCProvider()
        try await withTestApp(config: config, oidc: fake) { app in
            _ = try await login(app, fake, subject: "boss", name: "Boss")
            let other = try await login(app, fake, subject: "other", name: "Other")
            let otherUser = try await user(app, "other")
            otherUser.isAdmin = true
            try await otherUser.save(on: app.db)
            let boss = try await user(app, "boss")
            let result = try await browserPost(app, "/admin/users/\(try boss.requireID())/admin", form: ["value": "false"],
                                               headers: other.adding(["HX-Request": "true"]))
            #expect(result.status == .conflict)
            #expect(result.body.contains(Texts.de.adminBySubject))
        }
    }

    @Test func forceLogoutEndsSessions() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let admin = try await login(app, fake, subject: "admin")
            let bea = try await login(app, fake, subject: "bea", name: "Bea")
            let beaUser = try await user(app, "bea")
            #expect(try await browserGet(app, "/", headers: bea).status == .ok)
            let result = try await browserPost(app, "/admin/users/\(try beaUser.requireID())/logout", form: [:],
                                               headers: admin.adding(["HX-Request": "true"]))
            #expect(result.status == .ok)
            let after = try await browserGet(app, "/", headers: bea)
            #expect(after.status == .seeOther)
            #expect(after.location == "/login")
        }
    }

    @Test func deleteUserKeepsRecipesRemovesRatings() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let admin = try await login(app, fake, subject: "admin")
            let bea = try await login(app, fake, subject: "bea", name: "Bea")
            let beaUser = try await user(app, "bea")
            let recipe = try await seedRecipe(app, title: "Brot", by: beaUser)
            try await RatingService(db: app.db, texts: .de).set(recipeID: recipe.requireID(), user: beaUser, stars: 5, comment: nil)
            let result = try await browserPost(app, "/admin/users/\(try beaUser.requireID())/delete", form: [:],
                                               headers: admin.adding(["HX-Request": "true"]))
            #expect(result.status == .ok)
            #expect(try await Recipe.query(on: app.db).count() == 1)
            #expect(try await Recipe.query(on: app.db).first()?.$createdBy.id == nil)
            #expect(try await RecipeRating.query(on: app.db).count() == 0)
            #expect(try await browserGet(app, "/", headers: bea).status == .seeOther)
        }
    }

    @Test func deletedUserGetsNewEmptyAccountOnNextLogin() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let admin = try await login(app, fake, subject: "admin")
            _ = try await login(app, fake, subject: "bea", name: "Bea")
            let old = try await user(app, "bea")
            _ = try await browserPost(app, "/admin/users/\(try old.requireID())/delete", form: [:], headers: admin.adding(["HX-Request": "true"]))
            _ = try await login(app, fake, subject: "bea", name: "Bea")
            let new = try await user(app, "bea")
            #expect(new.id != old.id)
            #expect(!new.isAdmin)
        }
    }

    @Test func confirmationsSitOnTheForms() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let admin = try await login(app, fake, subject: "admin")
            _ = try await login(app, fake, subject: "bea", name: "Bea")
            let body = try await browserGet(app, "/admin/users", headers: admin).body
            #expect(body.contains(#"hx-swap="outerHTML" hx-confirm="\#(Texts.de.confirmDeleteUser("Bea"))""#))
            #expect(!body.contains(#"<button type="submit" class="danger" hx-confirm"#))
        }
    }
}
