@testable import App
import Elementary
import Testing
import VaporTesting

@Suite("ErrorPages")
struct ErrorPagesTests {
    @Test func notFoundIsHTMLInGerman() async throws {
        try await withTestApp { app in
            try await app.testing().test(.GET, "nope", headers: [:]) { res async in
                #expect(res.status == .notFound)
                #expect(res.headers.contentType?.description.hasPrefix("text/html") == true)
                #expect(res.body.string.contains(Texts.de.notFound))
                #expect(res.body.string.contains("· CookSwifty</title>"))
            }
        }
    }

    @Test func htmxErrorsGoToFlash() async throws {
        try await withTestApp { app in
            try await app.testing().test(.GET, "nope", headers: ["HX-Request": "true"]) { res async in
                #expect(res.status == .notFound)
                #expect(res.headers.first(name: "HX-Retarget") == "#flash")
                #expect(!res.body.string.contains("<html"))
            }
        }
    }

    @Test func htmxSwapsErrorStatuses() {
        let html = PageLayout(title: "x", nav: nil, texts: .de) { p { "x" } }.render()
        #expect(html.contains(#"[45]..&quot;,&quot;swap&quot;:true"#))
    }
}
