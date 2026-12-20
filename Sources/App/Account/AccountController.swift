import Elementary
import Vapor

/// `GET /account`: name, provider ID and issuer (to pass on to an admin), sign-out.
struct AccountController {
    func register(on routes: any RoutesBuilder) {
        routes.get("account", use: page)
    }

    func page(req: Request) async throws -> Response {
        try await HTMLResponse(AccountPage(nav: try await req.nav(.account), user: try req.currentUser, texts: req.texts))
            .encodeResponse(for: req)
    }
}

struct AccountPage: HTML {
    let nav: NavContext
    let user: User
    let texts: Texts

    var body: some HTML {
        PageLayout(title: texts.accountTitle, nav: nav, texts: texts) {
            h1 { texts.accountTitle }
            dl(.class("facts panel")) {
                dt { texts.accountName }
                dd { user.displayName }
                dt { texts.accountSubject }
                dd { code { user.subject } }
                dt { texts.accountIssuer }
                dd { code { user.issuer } }
            }
            p(.class("muted")) { texts.accountHint }
            form(.method(.post), .action("/logout")) {
                button(.type(.submit)) { texts.logout }
            }
        }
    }
}
