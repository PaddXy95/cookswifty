@testable import App
import Fluent
import Foundation
import OIDCKitTesting
import Testing
import Vapor
import VaporTesting

@Suite("AccountDevices")
struct AccountDevicesTests {
    @Test func accountListsAndRevokesDevices() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let user = try #require(try await User.query(on: app.db).first())
            _ = try await APITokenService(db: app.db, texts: .de).issue(userID: try user.requireID(), name: "Pats iPhone")
            let page = try await browserGet(app, "/account", headers: headers)
            #expect(page.body.contains(Texts.de.devicesTitle))
            #expect(page.body.contains("Pats iPhone"))
            let device = try #require(try await APIToken.query(on: app.db).first())
            let result = try await browserPost(app, "/account/devices/\(try device.requireID())/delete", form: [:], headers: headers)
            #expect(result.status == .seeOther)
            #expect(try await APIToken.query(on: app.db).count() == 0)
        }
    }

    @Test func cannotRevokeAnotherUsersDevice() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let bea = try await createUser(app, subject: "bea", name: "Bea")
            _ = try await APITokenService(db: app.db, texts: .de).issue(userID: try bea.requireID(), name: "Beas iPad")
            let device = try #require(try await APIToken.query(on: app.db).first())
            let result = try await browserPost(app, "/account/devices/\(try device.requireID())/delete", form: [:], headers: headers)
            #expect(result.status == .notFound)
            #expect(try await APIToken.query(on: app.db).count() == 1)
        }
    }
}
