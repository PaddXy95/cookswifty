import Elementary
import Foundation
import Vapor

/// Admin → Benutzer (users): list and htmx actions; each action answers with the refreshed list.
struct AdminUsersController {
    func register(on routes: any RoutesBuilder) {
        let admin = routes.grouped(RequireAdminMiddleware()).grouped("admin", "users")
        admin.get(use: page)
        admin.post(":id", "admin", use: setAdmin)
        admin.post(":id", "logout", use: forceLogout)
        admin.post(":id", "delete", use: delete)
    }

    func page(req: Request) async throws -> Response {
        let users = try await req.adminUsers.list()
        return try await HTMLResponse(AdminUsersPage(nav: try await req.nav(.admin), table: table(req, users), texts: req.texts))
            .encodeResponse(for: req)
    }

    struct AdminForm: Content { var value: String? }

    func setAdmin(req: Request) async throws -> Response {
        let value = try req.content.decode(AdminForm.self).value == "true"
        try await req.adminUsers.setAdmin(try userID(req), value, by: try req.currentUser)
        return try await refreshed(req)
    }

    func forceLogout(req: Request) async throws -> Response {
        try await req.adminUsers.forceLogout(try userID(req))
        return try await refreshed(req)
    }

    func delete(req: Request) async throws -> Response {
        try await req.adminUsers.delete(try userID(req), by: try req.currentUser)
        return try await refreshed(req)
    }

    private func userID(_ req: Request) throws -> UUID {
        guard let id = req.parameters.get("id").flatMap(UUID.init(uuidString:)) else { throw Abort(.notFound) }
        return id
    }

    private func table(_ req: Request, _ users: [User]) throws -> UsersTable {
        UsersTable(users: users, currentID: try req.currentUser.id, adminSubjects: req.application.appConfig.adminSubjects,
                   texts: req.texts)
    }

    private func refreshed(_ req: Request) async throws -> Response {
        if req.isHTMX {
            return try await HTMLResponse(try table(req, try await req.adminUsers.list())).encodeResponse(for: req)
        }
        return req.redirect(to: "/admin/users", redirectType: .normal)
    }
}

/// The users table (`#users`).
struct UsersTable: HTML {
    let users: [User]
    let currentID: UUID?
    let adminSubjects: Set<String>
    let texts: Texts

    var body: some HTML {
        div(.id("users"), .class("table-wrap")) {
            table {
                thead {
                    tr {
                        th { texts.columnName }
                        th { texts.columnSubject }
                        th { texts.columnAdmin }
                        th { texts.columnLastLogin }
                        th {}
                    }
                }
                tbody {
                    for user in users {
                        UserRow(user: user, isSelf: user.id == currentID, fixedAdmin: adminSubjects.contains(user.subject), texts: texts)
                    }
                }
            }
        }
    }
}

/// One row of the users table with its actions (none for the own account).
struct UserRow: HTML {
    let user: User
    let isSelf: Bool
    /// Admin through `ADMIN_SUBJECTS` (cannot be revoked).
    let fixedAdmin: Bool
    let texts: Texts

    private var id: String { user.id?.uuidString ?? "" }

    var body: some HTML {
        tr {
            td {
                user.displayName
                if isSelf {
                    " "
                    span(.class("muted")) { texts.you }
                }
            }
            td { code { user.subject } }
            td { user.isAdmin ? "✓" : "" }
            td { user.lastLoginAt.map { texts.date($0) } ?? texts.never }
            td {
                if !isSelf {
                    div(.class("actions")) {
                        if !(fixedAdmin && user.isAdmin) {
                            action("/admin/users/\(id)/admin", user.isAdmin ? texts.revokeAdmin : texts.makeAdmin,
                                   value: user.isAdmin ? "false" : "true", confirm: nil, danger: false)
                        }
                        action("/admin/users/\(id)/logout", texts.forceLogout, value: nil,
                               confirm: texts.confirmForceLogout(user.displayName), danger: false)
                        action("/admin/users/\(id)/delete", texts.deleteUser, value: nil,
                               confirm: texts.confirmDeleteUser(user.displayName), danger: true)
                    }
                }
            }
        }
    }

    private func action(_ path: String, _ label: String, value: String?, confirm: String?, danger: Bool) -> some HTML {
        // hx-confirm belongs on the element carrying hx-post (htmx looks there and upwards, never at the button).
        form(.method(.post), .action(path), .custom(name: "hx-post", value: path), .custom(name: "hx-target", value: "#users"),
             .custom(name: "hx-swap", value: "outerHTML")) {
            if let value { input(.type(.hidden), .name("value"), .value(value)) }
            button(.type(.submit), .class(danger ? "danger" : "")) { label }
        }
        .attributes(.custom(name: "hx-confirm", value: confirm ?? ""), when: confirm != nil)
    }
}

/// Admin → Benutzer page.
struct AdminUsersPage: HTML {
    let nav: NavContext
    let table: UsersTable
    let texts: Texts

    var body: some HTML {
        PageLayout(title: texts.adminUsersTitle, nav: nav, texts: texts) {
            h1 { texts.adminUsersTitle }
            p(.class("muted")) { texts.adminUsersHint }
            table
        }
    }
}
