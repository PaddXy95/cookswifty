@testable import App
import Foundation
import OIDCKitTesting
import Testing
import Vapor
import VaporTesting

/// Minimal valid-looking headers of the accepted formats.
enum ImageBytes {
    static let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0]) + Data(repeating: 1, count: 64)
    static let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + Data(repeating: 2, count: 64)
    static let webp = Data("RIFF".utf8) + Data([0, 0, 0, 0]) + Data("WEBP".utf8) + Data(repeating: 3, count: 64)
    static let html = Data("<html><script>alert(1)</script></html>".utf8)
}

@Suite("Images")
struct ImageTests {
    func store(_ app: Application) -> ImageStore { app.images }

    @Test func detectsKindsByMagicBytes() {
        #expect(ImageStore.kind(of: ImageBytes.jpeg) == .jpeg)
        #expect(ImageStore.kind(of: ImageBytes.png) == .png)
        #expect(ImageStore.kind(of: ImageBytes.webp) == .webp)
        #expect(ImageStore.kind(of: ImageBytes.html) == nil)
        #expect(ImageStore.kind(of: Data()) == nil)
    }

    @Test func saveWritesFileWithUUIDName() async throws {
        try await withTestApp { app in
            let name = try store(app).save(ImageBytes.png, texts: .de)
            #expect(ImageStore.isValidName(name))
            #expect(name.hasSuffix(".png"))
            #expect(FileManager.default.contents(atPath: try #require(store(app).url(name)).path) == ImageBytes.png)
        }
    }

    @Test func disguisedHTMLRejected() async throws {
        try await withTestApp { app in
            do {
                _ = try store(app).save(ImageBytes.html, texts: .de)
                Issue.record("expected 422")
            } catch let error as any AbortError {
                #expect(error.status == .unprocessableEntity)
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: store(app).directory.path).isEmpty)
        }
    }

    @Test func tooLargeRejected() async throws {
        try await withTestApp { app in
            let big = ImageBytes.jpeg + Data(count: 10_485_760)
            do {
                _ = try store(app).save(big, texts: .de)
                Issue.record("expected 413")
            } catch let error as any AbortError {
                #expect(error.status == .payloadTooLarge)
            }
        }
    }

    @Test func servedOnlyWhenLoggedIn() async throws {
        try await withTestApp { app in
            let name = try store(app).save(ImageBytes.jpeg, texts: .de)
            let result = try await browserGet(app, "/images/\(name)", headers: .sameOrigin)
            #expect(result.status == .seeOther)
            #expect(result.location == "/login")
        }
    }

    @Test func servedWithCacheHeaders() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            let name = try store(app).save(ImageBytes.webp, texts: .de)
            try await app.testing().test(.GET, "images/\(name)", headers: headers) { res async in
                #expect(res.status == .ok)
                #expect(res.headers.contentType == HTTPMediaType(type: "image", subType: "webp"))
                #expect(res.headers.first(name: .cacheControl) == "private, max-age=31536000, immutable")
                #expect(res.headers.first(name: "X-Content-Type-Options") == "nosniff")
                #expect(res.body.readableBytes == ImageBytes.webp.count)
            }
        }
    }

    @Test func pathTricksAre404() async throws {
        let fake = FakeOIDCProvider()
        try await withTestApp(oidc: fake) { app in
            let headers = try await login(app, fake)
            for path in ["/images/..%2Fcookswifty.sqlite", "/images/abc.jpg", "/images/\(UUID().uuidString.lowercased()).svg",
                         "/images/\(UUID().uuidString.lowercased()).jpg", "/images/..%2Ftoken.key"] {
                let result = try await browserGet(app, path, headers: headers)
                // Vapor's FileMiddleware already refuses `..` with 403 before routing; either way nothing is served.
                #expect([.notFound, .forbidden].contains(result.status), "\(path)")
                #expect(!result.body.contains("SQLite"))
            }
        }
    }

    @Test func deleteRemovesFile() async throws {
        try await withTestApp { app in
            let name = try store(app).save(ImageBytes.jpeg, texts: .de)
            let path = try #require(store(app).url(name)).path
            store(app).delete(name)
            #expect(!FileManager.default.fileExists(atPath: path))
            store(app).delete("../../etc/passwd")
        }
    }
}
