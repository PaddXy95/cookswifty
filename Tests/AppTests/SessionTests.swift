@testable import App
import Crypto
import Fluent
import Foundation
import Testing
import VaporTesting

@Suite("Sessions")
struct SessionTests {
    @Test func signedInRequestKnowsTheUser() async throws {
        try await withTestApp { app in
            let headers = try await testLogin(app, name: "Bea")
            try await app.testing().test(.GET, "_test/me", headers: headers) { res async in
                #expect(res.status == .ok)
                #expect(res.body.string == "Bea")
            }
        }
    }

    @Test func anonymousIsRedirectedToLogin() async throws {
        try await withTestApp { app in
            try await app.testing().test(.GET, "_test/me", headers: [:]) { res async in
                #expect(res.status == .seeOther)
                #expect(res.headers.first(name: .location) == "/login?returnTo=%2F_test%2Fme")
            }
            try await app.testing().test(.GET, "_test/me", headers: ["HX-Request": "true"]) { res async in
                #expect(res.headers.first(name: "HX-Redirect") == "/login")
            }
        }
    }

    @Test func onlyHashOfCookieIsStored() async throws {
        try await withTestApp { app in
            let headers = try await testLogin(app)
            let cookie = try #require(headers.first(name: .cookie)?.replacingOccurrences(of: "cookswifty_session=", with: ""))
            let rows = try await WebSession.query(on: app.db).all()
            #expect(rows.count == 1)
            #expect(rows[0].keyHash != cookie)
            #expect(rows[0].keyHash == WebSession.hash(cookie))
        }
    }

    @Test func sessionRowKnowsItsUser() async throws {
        try await withTestApp { app in
            _ = try await testLogin(app)
            let user = try #require(try await User.query(on: app.db).first())
            #expect(try await WebSession.query(on: app.db).first()?.userID == user.id)
        }
    }

    @Test func idleSessionExpires() async throws {
        try await withTestApp { app in
            let headers = try await testLogin(app)
            try await WebSession.query(on: app.db).set(\.$lastUsedAt, to: Date().addingTimeInterval(-31 * 86_400)).update()
            try await app.testing().test(.GET, "_test/me", headers: headers) { res async in
                #expect(res.status == .seeOther)
            }
            #expect(try await WebSession.query(on: app.db).count() == 0)
        }
    }

    @Test func sessionEndsAfterMaxLifetimeEvenWhenUsed() async throws {
        try await withTestApp { app in
            let headers = try await testLogin(app)
            let row = try #require(try await WebSession.query(on: app.db).first())
            #expect(row.data["signedInAt"] != nil)
            var data = row.data
            data["signedInAt"] = String(Date().addingTimeInterval(-8 * 86_400).timeIntervalSince1970)
            try await WebSession.query(on: app.db).set(\.$data, to: data).update()
            try await app.testing().test(.GET, "_test/me", headers: headers) { res async in
                #expect(res.status == .seeOther)
            }
            #expect(try await WebSession.query(on: app.db).count() == 0)
        }
    }

    @Test func signedInSessionWithoutSignInTimeEnds() async throws {
        try await withTestApp { app in
            let headers = try await testLogin(app)
            let row = try #require(try await WebSession.query(on: app.db).first())
            var data = row.data
            data["signedInAt"] = nil
            try await WebSession.query(on: app.db).set(\.$data, to: data).update()
            try await app.testing().test(.GET, "_test/me", headers: headers) { res async in
                #expect(res.status == .seeOther)
            }
        }
    }

    @Test func deletedUserSessionRedirectsToLogin() async throws {
        try await withTestApp { app in
            let headers = try await testLogin(app)
            try await User.query(on: app.db).delete()
            try await app.testing().test(.GET, "_test/me", headers: headers) { res async in
                #expect(res.status == .seeOther)
                #expect(res.headers.first(name: .location) == "/login?returnTo=%2F_test%2Fme")
            }
            try await app.testing().test(.GET, "_test/me", headers: headers.adding(["HX-Request": "true"])) { res async in
                #expect(res.headers.first(name: "HX-Redirect") == "/login")
            }
        }
    }

    @Test func deleteAllForUser() async throws {
        try await withTestApp { app in
            let headers = try await testLogin(app)
            _ = try await testLogin(app)
            let user = try #require(try await User.query(on: app.db).first())
            try await WebSession.deleteAll(for: user.requireID(), on: app.db)
            try await app.testing().test(.GET, "_test/me", headers: headers) { res async in
                #expect(res.status == .seeOther)
            }
        }
    }
}
