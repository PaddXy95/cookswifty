import Elementary

/// „Gerät verbinden“ (connect device): the person confirms that an app may use their account.
struct AuthorizePage: HTML {
    let params: APIAuthorizeController.Params
    let user: User
    let texts: Texts

    var body: some HTML {
        PageLayout(title: texts.authorizeTitle, nav: nil, texts: texts) {
            form(.class("card import-form"), .method(.post), .action("/api/authorize")) {
                h1 { texts.authorizeTitle }
                p { texts.authorizeText(params.device_name, user.displayName) }
                p(.class("muted")) { texts.authorizeHint }
                hidden("redirect_uri", params.redirect_uri)
                hidden("state", params.state)
                hidden("code_challenge", params.code_challenge)
                hidden("code_challenge_method", params.code_challenge_method)
                hidden("device_name", params.device_name)
                div(.class("actions")) {
                    button(.type(.submit), .name("decision"), .custom(name: "value", value: "connect"), .class("primary")) { texts.authorizeConnect }
                    button(.type(.submit), .name("decision"), .custom(name: "value", value: "cancel")) { texts.cancel }
                }
            }
        }
    }

    private func hidden(_ name: String, _ value: String) -> some HTML {
        input(.type(.hidden), .name(name), .value(value))
    }
}
