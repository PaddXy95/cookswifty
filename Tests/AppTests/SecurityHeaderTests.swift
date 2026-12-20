@testable import App
import Testing
import VaporTesting

@Suite("SecurityHeaders")
struct SecurityHeaderTests {
    @Test func framesAreDenied() async throws {
        try await withTestApp { app in
            try await app.testing().test(.GET, "healthz", headers: [:]) { res async in
                #expect(res.headers.first(name: "X-Frame-Options") == "DENY")
                #expect(res.headers.first(name: "Content-Security-Policy")?.contains("frame-ancestors 'none'") == true)
            }
        }
    }

    @Test func postWithForeignOriginIsRejected() async throws {
        try await withTestApp { app in
            try await app.testing().test(.POST, "healthz", headers: ["Origin": "https://evil.example"]) { res async in
                #expect(res.status == .forbidden)
                #expect(res.body.string.contains(Texts.de.originRejected))
            }
        }
    }

    @Test func postWithOwnOriginPassesTheCheck() async throws {
        try await withTestApp { app in
            try await app.testing().test(.POST, "healthz", headers: ["Origin": "http://localhost:8080"]) { res async in
                #expect(res.status == .notFound)
            }
        }
    }

    @Test func postWithoutOriginOnlyForHTMX() async throws {
        try await withTestApp { app in
            try await app.testing().test(.POST, "healthz", headers: [:]) { res async in
                #expect(res.status == .forbidden)
            }
            try await app.testing().test(.POST, "healthz", headers: ["HX-Request": "true"]) { res async in
                #expect(res.status == .notFound)
            }
        }
    }
}
