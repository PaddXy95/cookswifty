@testable import App
import Testing
import VaporTesting

@Suite("Health")
struct HealthTests {
    @Test func healthzSaysOK() async throws {
        try await withTestApp { app in
            try await app.testing().test(.GET, "healthz", headers: [:]) { res async in
                #expect(res.status == .ok)
                #expect(res.body.string == "ok")
            }
        }
    }

    @Test func versionIsJSON() async throws {
        try await withTestApp { app in
            try await app.testing().test(.GET, "version", headers: [:]) { res async in
                #expect(res.status == .ok)
                #expect(res.body.string.contains(#""version":"dev""#))
            }
        }
    }
}
