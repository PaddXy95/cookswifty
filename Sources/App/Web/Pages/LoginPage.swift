import Elementary
import Vapor

/// The sign-in page: one button to the provider, optionally an error with a retry link.
struct LoginPage: HTML {
    let providerName: String
    let error: String?
    /// A validated local path to return to after signing in.
    var returnTo: String? = nil
    let texts: Texts

    private var startPath: String {
        guard let returnTo else { return "/auth/start" }
        return "/auth/start?returnTo=" + formEncodeComponent(returnTo)
    }

    var body: some HTML {
        PageLayout(title: texts.loginTitle, nav: nil, texts: texts) {
            img(.class("login-icon"), .src("/favicon.svg"), .alt(""), .width(72), .height(72))
            h1 { "CookSwifty" }
            p(.class("muted")) { texts.loginIntro }
            if let error {
                p(.class("error"), .custom(name: "role", value: "alert")) { error }
            }
            p { a(.class("button primary"), .href(startPath)) { error == nil ? texts.loginWith(providerName) : texts.loginAgain } }
        }
    }
}
