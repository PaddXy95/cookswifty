import Elementary
import Vapor

/// Small stand-alone error page (no navigation) with the status code, the message and a link to the start page.
struct ErrorPage: HTML {
    let status: HTTPStatus
    let message: String
    let texts: Texts

    var body: some HTML {
        PageLayout(title: texts.errorTitle(status.code), nav: nil, texts: texts) {
            h1 { texts.errorTitle(status.code) }
            p(.class("error"), .custom(name: "role", value: "alert")) { message }
            p { a(.href("/")) { texts.backToStart } }
        }
    }
}
