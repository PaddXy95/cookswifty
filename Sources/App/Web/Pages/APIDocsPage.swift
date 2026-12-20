import Elementary

/// `/api`: what the App API is for, with links to the spec and the documentation (no foreign scripts).
struct APIDocsPage: HTML {
    static let docsURL = "https://github.com/PaddXy95/cookswifty/blob/main/docs/app-api.md"
    let texts: Texts

    var body: some HTML {
        PageLayout(title: texts.apiDocsTitle, nav: nil, texts: texts) {
            section(.class("card import-form")) {
                h1 { texts.apiDocsTitle }
                p { texts.apiDocsIntro }
                ul {
                    li { a(.href("/api/openapi.yaml")) { texts.apiDocsSpec } }
                    li { a(.href(Self.docsURL), .target(.blank), .rel("noopener noreferrer")) { texts.apiDocsGuide } }
                }
            }
        }
    }
}
