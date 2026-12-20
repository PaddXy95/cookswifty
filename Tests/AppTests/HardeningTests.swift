@testable import App
import Fluent
import Foundation
import OIDCKitTesting
import Testing
import Vapor
import VaporTesting

@Suite("Hardening")
struct HardeningTests {
    @Test func logTextHasNoControlCharacters() {
        #expect("a\nb\u{1b}[31m\r".logSafe == "a?b?[31m?")
        #expect(String(repeating: "x", count: 500).logSafe.count == 201)
    }

    @Test func titleLosesControlCharacters() throws {
        let valid = try RecipeService.validate(RecipeInput(title: "Ab\ncd\u{7}"), texts: .de)
        #expect(valid.title == "Ab cd")
    }

    @Test func pagesSendSecurityHeaders() async throws {
        try await withTestApp { app in
            try await app.testing().test(.GET, "login") { res async in
                let csp = res.headers.first(name: "Content-Security-Policy") ?? ""
                #expect(csp.contains("default-src 'self'"))
                #expect(csp.contains("script-src 'self'"))
                #expect(csp.contains("object-src 'none'"))
                #expect(csp.contains("base-uri 'none'"))
                #expect(csp.contains("frame-ancestors 'none'"))
                #expect(res.headers.first(name: "X-Content-Type-Options") == "nosniff")
                #expect(res.headers.first(name: "Referrer-Policy") == "same-origin")
                #expect(res.headers.first(name: .cacheControl) == "no-store")
                #expect(res.body.string.contains("&quot;allowEval&quot;:false"))
                #expect(res.body.string.contains("&quot;historyCacheSize&quot;:0"))
            }
            try await app.testing().test(.GET, "css/app.css") { res async in
                #expect(res.headers.first(name: "X-Content-Type-Options") == "nosniff")
                #expect(res.headers.first(name: .cacheControl) != "no-store")
            }
        }
    }

    @Test func twoAdminsRevokingEachOtherKeepOne() async throws {
        try await withTestApp { app in
            for _ in 0..<20 {
                let anna = try await createUser(app, subject: "a-\(UUID())", name: "Anna", isAdmin: true)
                let bea = try await createUser(app, subject: "b-\(UUID())", name: "Bea", isAdmin: true)
                try await User.query(on: app.db).filter(\.$id != anna.id!).filter(\.$id != bea.id!).set(\.$isAdmin, to: false).update()
                let service = AdminUsersService(db: app.db, adminSubjects: [], texts: .de, lock: app.accountLock)
                async let first: Void? = try? service.setAdmin(try bea.requireID(), false, by: anna)
                async let second: Void? = try? service.setAdmin(try anna.requireID(), false, by: bea)
                _ = await (first, second)
                #expect(try await User.query(on: app.db).filter(\.$isAdmin == true).count() >= 1)
            }
        }
    }

    /// Phones snap a tap to the nearest clickable element; the hidden star radios must not be one.
    @Test func starRadiosTakeNoTaps() throws {
        let css = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Public/css/app.css"), encoding: .utf8)
        let rule = try #require(css.split(separator: "\n").first { $0.hasPrefix(".star-row input {") })
        #expect(rule.contains("pointer-events: none"))
    }
}
