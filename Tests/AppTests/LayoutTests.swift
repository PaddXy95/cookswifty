@testable import App
import Elementary
import Testing
import VaporTesting

@Suite("Layout")
struct LayoutTests {
    @Test func germanLayoutHasLangAndViewport() {
        let html = PageLayout(title: "Test", nav: nil, texts: .de) { p { "Inhalt" } }.render()
        #expect(html.contains(#"<html lang="de""#))
        #expect(html.contains("viewport-fit=cover"))
        #expect(html.contains("/manifest.webmanifest"))
        #expect(html.contains("Test · CookSwifty</title>"))
        #expect(html.contains(#"id="flash""#))
    }

    @Test func englishLayoutUsesEnglish() async throws {
        var config = AppConfig.testing
        config.language = .en
        try await withTestApp(config: config) { app in
            try await app.testing().test(.GET, "nope", headers: [:]) { res async in
                #expect(res.status == .notFound)
                #expect(res.body.string.contains(#"<html lang="en""#))
                #expect(res.body.string.contains(Texts.en.notFound))
            }
        }
    }

    @Test func manifestIsServed() async throws {
        try await withTestApp { app in
            try await app.testing().test(.GET, "manifest.webmanifest", headers: [:]) { res async in
                #expect(res.status == .ok)
                #expect(res.body.string.contains("standalone"))
                #expect(res.body.string.contains("CookSwifty"))
            }
        }
    }

    @Test func noHxBoost() {
        let nav = NavContext(displayName: "Anna", isAdmin: true, active: .recipes)
        let html = PageLayout(title: "Test", nav: nav, texts: .de) { p { "x" } }.render()
        #expect(!html.contains("hx-boost"))
        #expect(html.contains("Anna"))
    }

    @Test func textsFormatPerLanguage() {
        #expect(Texts.de.number(4.25, fractionDigits: 1) == "4,3" || Texts.de.number(4.25, fractionDigits: 1) == "4,2")
        #expect(Texts.en.number(4.5, fractionDigits: 1) == "4.5")
    }
}
