@testable import App
import Fluent
import Foundation
import Testing
import Vapor
import VaporTesting

@Suite("APIAdmin")
struct APIAdminTests {
    @Test func nonAdmin403OnEveryEndpoint() async throws {
        try await withTestApp { app in
            let (token, _) = try await apiToken(app)
            let bea = try await createUser(app, subject: "bea", name: "Bea")
            let id = try bea.requireID()
            let calls: [(HTTPMethod, String, Any?)] = [
                (.GET, "api/v1/admin/users", nil), (.PUT, "api/v1/admin/users/\(id)/admin", ["isAdmin": true]),
                (.POST, "api/v1/admin/users/\(id)/logout", nil), (.DELETE, "api/v1/admin/users/\(id)", nil),
            ]
            for (method, path, json) in calls {
                let (status, body) = try await apiSend(app, method, path, token: token, json: json)
                #expect(status == .forbidden, "\(method) \(path)")
                #expect(jsonObject(body)?["code"] as? String == "forbidden")
            }
            #expect(try await User.find(id, on: app.db)?.isAdmin == false)
        }
    }

    @Test func listUsers() async throws {
        try await withTestApp { app in
            let (token, _) = try await apiToken(app, subject: "admin", name: "Admin", isAdmin: true)
            _ = try await createUser(app, subject: "bea", name: "Bea")
            let (status, body) = try await apiSend(app, .GET, "api/v1/admin/users", token: token)
            #expect(status == .ok)
            let users = jsonArray(body) ?? []
            #expect(users.map { $0["displayName"] as? String } == ["Admin", "Bea"])
            #expect(users.first?["subject"] as? String == "admin")
            #expect(users.first?["isAdmin"] as? Bool == true)
        }
    }

    @Test func grantAndRevoke() async throws {
        try await withTestApp { app in
            let (token, _) = try await apiToken(app, subject: "admin", name: "Admin", isAdmin: true)
            let bea = try await createUser(app, subject: "bea", name: "Bea")
            let path = "api/v1/admin/users/\(try bea.requireID())/admin"
            let (status, body) = try await apiSend(app, .PUT, path, token: token, json: ["isAdmin": true])
            #expect(status == .ok)
            #expect(jsonObject(body)?["isAdmin"] as? Bool == true)
            #expect(try await apiSend(app, .PUT, path, token: token, json: ["isAdmin": false]).status == .ok)
            #expect(try await User.find(bea.id, on: app.db)?.isAdmin == false)
        }
    }

    @Test func rulesGive409() async throws {
        try await withTestApp { app in
            let (token, admin) = try await apiToken(app, subject: "admin", name: "Admin", isAdmin: true)
            let (status, body) = try await apiSend(app, .PUT, "api/v1/admin/users/\(try admin.requireID())/admin", token: token,
                                                   json: ["isAdmin": false])
            #expect(status == .conflict)
            #expect(jsonObject(body)?["code"] as? String == "conflict")
            #expect(jsonObject(body)?["message"] as? String == Texts.de.notYourself)
            #expect(try await apiSend(app, .DELETE, "api/v1/admin/users/\(try admin.requireID())", token: token).status == .conflict)
        }
    }

    @Test func forceLogoutEndsSessionsAndTokens() async throws {
        try await withTestApp { app in
            let (token, _) = try await apiToken(app, subject: "admin", name: "Admin", isAdmin: true)
            let (beaToken, bea) = try await apiToken(app, subject: "bea", name: "Bea")
            #expect(try await apiSend(app, .POST, "api/v1/admin/users/\(try bea.requireID())/logout", token: token).status == .noContent)
            #expect(try await apiSend(app, .GET, "api/v1/me", token: beaToken).status == .unauthorized)
        }
    }

    @Test func deleteUser() async throws {
        try await withTestApp { app in
            let (token, _) = try await apiToken(app, subject: "admin", name: "Admin", isAdmin: true)
            let bea = try await createUser(app, subject: "bea", name: "Bea")
            #expect(try await apiSend(app, .DELETE, "api/v1/admin/users/\(try bea.requireID())", token: token).status == .noContent)
            #expect(try await User.find(bea.id, on: app.db) == nil)
            #expect(try await apiSend(app, .DELETE, "api/v1/admin/users/\(UUID())", token: token).status == .notFound)
        }
    }
}
