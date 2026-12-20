import Fluent
import Elementary
import Foundation
import Vapor

/// `GET /account`: name, provider ID and issuer (to pass on to an admin), sign-out.
struct AccountController {
    func register(on routes: any RoutesBuilder) {
        routes.get("account", use: page)
        routes.post("account", "devices", ":id", "delete", use: revokeDevice)
    }

    func page(req: Request) async throws -> Response {
        let user = try req.currentUser
        let devices = try await APITokenService(db: req.db, texts: req.texts).list(userID: try user.requireID())
        return try await HTMLResponse(AccountPage(nav: try await req.nav(.account), user: user, devices: devices, texts: req.texts))
            .encodeResponse(for: req)
    }

    /// `POST /account/devices/:id/delete`: signs one of the own devices out (another person's → 404).
    func revokeDevice(req: Request) async throws -> Response {
        guard let id = req.parameters.get("id", as: UUID.self) else { throw Abort(.notFound) }
        do {
            try await APITokenService(db: req.db, texts: req.texts).revoke(id: id, userID: try req.currentUser.requireID())
        } catch let error as APIError where error.code == "not_found" {
            throw Abort(.notFound)
        }
        req.logger.info("Device signed out by \(req.actorName)")
        return req.redirect(to: "/account", redirectType: .normal)
    }
}

struct AccountPage: HTML {
    let nav: NavContext
    let user: User
    let devices: [APIToken]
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
            h2 { texts.devicesTitle }
            if devices.isEmpty {
                p(.class("muted")) { texts.devicesEmpty }
            } else {
                ul(.class("device-list")) {
                    for device in devices {
                        li {
                            span {
                                strong { device.name }
                                " · "
                                span(.class("muted")) { texts.deviceSince(texts.dateTime(device.createdAt)) }
                            }
                            form(.method(.post), .action("/account/devices/\(device.id?.uuidString ?? "")/delete")) {
                                button(.type(.submit), .class("link-button")) { texts.deviceRevoke }
                            }
                        }
                    }
                }
            }
            form(.method(.post), .action("/logout")) {
                button(.type(.submit)) { texts.logout }
            }
        }
    }
}
