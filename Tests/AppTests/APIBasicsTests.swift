@testable import App
import Foundation
import Testing
import Vapor
import VaporTesting

@Suite("APIBasics")
struct APIBasicsTests {
    @Test func versionWithoutLogin() async throws {
        try await withTestApp { app in
            try await app.testing().test(.GET, "api/v1/version") { res async throws in
                #expect(res.status == .ok)
                let body = jsonObject(res.body)
                #expect(body?["api"] as? String == "1")
                #expect(body?["server"] as? String != nil)
            }
        }
    }

    @Test func unknownPathIsJSONError() async throws {
        try await withTestApp { app in
            try await app.testing().test(.GET, "api/v1/nope") { res async throws in
                #expect(res.status == .notFound)
                let body = jsonObject(res.body) as? [String: String]
                #expect(body?["code"] == "not_found")
                #expect(body?["message"] == Texts.de.notFound)
            }
        }
    }

    @Test func specIsServed() async throws {
        try await withTestApp { app in
            try await app.testing().test(.GET, "api/openapi.yaml") { res async in
                #expect(res.status == .ok)
                #expect(res.body.string.contains("openapi: 3.1"))
                #expect(res.body.string.contains("/v1/version"))
            }
        }
    }

    @Test func docsPageRenders() async throws {
        try await withTestApp { app in
            try await app.testing().test(.GET, "api") { res async in
                #expect(res.status == .ok)
                #expect(res.body.string.contains(#"href="/api/openapi.yaml""#))
            }
        }
    }

    @Test func apiPostSkipsOriginCheck() async throws {
        try await withTestApp { app in
            try await app.testing().test(.POST, "api/v1/version", headers: [:]) { res async in
                #expect(res.status != .forbidden)
            }
        }
    }

    @Test func webPostStillChecked() async throws {
        try await withTestApp { app in
            try await app.testing().test(.POST, "recipes", headers: [:]) { res async in
                #expect(res.status == .forbidden)
            }
        }
    }
}
