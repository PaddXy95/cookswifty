import Elementary

/// The pages that can be active in the navigation.
enum NavItem: Sendable, Equatable {
    case recipes, newRecipe, account, admin
}

/// What the page shell needs to know about the signed-in user and the current page (built per request by `req.nav(_:)`).
struct NavContext: Sendable {
    /// Shown next to the logout button.
    let displayName: String
    /// Adds the admin menu entry.
    let isAdmin: Bool
    /// The page being rendered; its menu entry is highlighted.
    let active: NavItem
    /// Target of the dice button in the header (with the current search on the list page); nil hides it (no recipes).
    var randomPath: String? = "/random"
}

/// The HTML document shell of every page: head, optional navigation and `main` with the `#flash` region.
struct PageLayout<Content: HTML>: HTMLDocument {
    let pageTitle: String
    let nav: NavContext?
    let texts: Texts
    let content: Content

    /// Creates the shell around a page's content.
    /// - Parameters:
    ///   - title: Page-specific part of the document title („ · CookSwifty“ is appended).
    ///   - nav: Navigation context, or nil for a page without navigation (login, errors).
    ///   - texts: The texts of the instance language.
    ///   - content: The page content.
    /// A page anyone may open through a public link: a plain header without menu, `noindex`.
    var publicView = false

    init(title: String, nav: NavContext?, texts: Texts, publicView: Bool = false, @ContentBuilder content: () -> Content) {
        self.pageTitle = title
        self.nav = nav
        self.texts = texts
        self.publicView = publicView
        self.content = content()
    }

    var title: String { "\(pageTitle) · CookSwifty" }
    var lang: String { texts.languageCode }
    var bodyAttributes: [HTMLAttribute<HTMLTag.body>] {
        (nav == nil && !publicView ? [.class("auth")] : []) + [.custom(name: "hx-indicator", value: "#page-loader")]
    }

    /// Viewport (with safe areas), htmx config (error responses are swapped too, a 204 is not), theme colors for light
    /// and dark, icons, the web manifest, and the stylesheet and htmx with their fingerprints.
    var head: some HTML {
        meta(.name(.viewport), .content("width=device-width, initial-scale=1, viewport-fit=cover"))
        if publicView { meta(.name("robots"), .content("noindex")) }
        meta(.name("htmx-config"), .content(#"{"responseHandling":[{"code":"204","swap":false},{"code":"[23]..","swap":true},{"code":"[45]..","swap":true,"error":true}],"allowEval":false,"includeIndicatorStyles":false,"historyCacheSize":0,"refreshOnHistoryMiss":true}"#))
        meta(.name("theme-color"), .content("#ffffff"), .custom(name: "media", value: "(prefers-color-scheme: light)"))
        meta(.name("theme-color"), .content("#1b1b20"), .custom(name: "media", value: "(prefers-color-scheme: dark)"))
        link(.rel(.icon), .href("/favicon.svg"), .custom(name: "type", value: "image/svg+xml"))
        link(.rel("apple-touch-icon"), .href("/apple-touch-icon.png"))
        link(.rel("manifest"), .href("/manifest.webmanifest"))
        link(.rel(.stylesheet), .href(AssetVersion.path("/css/app.css")))
        script(.src(AssetVersion.path("/js/htmx.min.js"))) {}
        script(.src(AssetVersion.path("/js/loader.js")), .custom(name: "defer", value: "")) {}
    }

    var body: some HTML {
        div(.id("page-loader"), .class("page-loader htmx-indicator"), .custom(name: "aria-hidden", value: "true")) {}
        if let nav {
            SiteNav(context: nav, texts: texts)
        } else if publicView {
            header(.class("site-header public-header")) {
                span(.class("brand")) {
                    img(.class("brand-mark"), .src("/favicon.svg"), .alt(""), .width(30), .height(30))
                    "CookSwifty"
                }
            }
        }
        main(.class("page")) {
            div(.id("flash"), .custom(name: "aria-live", value: "polite")) {}
            content
        }
    }
}
