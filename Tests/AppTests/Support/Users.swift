@testable import App
import Fluent
import Foundation
import OIDCKit
import Testing
import VaporTesting

/// Creates an account directly in the database.
@discardableResult
func createUser(_ app: Application, subject: String = "sub-1", name: String = "Anna", isAdmin: Bool = false) async throws -> User {
    let user = User(issuer: "https://id.example.test", subject: subject, displayName: name, username: name.lowercased(), isAdmin: isAdmin)
    try await user.create(on: app.db)
    return user
}

extension HTTPHeaders {
    /// A same-origin browser request.
    static var sameOrigin: HTTPHeaders { ["Origin": "http://localhost:8080", "Host": "localhost:8080"] }
    /// A same-origin htmx request.
    static var htmx: HTTPHeaders { sameOrigin.adding(["HX-Request": "true"]) }

    /// These headers plus `other` (replacing equal names).
    func adding(_ other: HTTPHeaders) -> HTTPHeaders {
        var copy = self
        for (name, value) in other { copy.replaceOrAdd(name: name, value: value) }
        return copy
    }
}

/// The value of a cookie set by a response.
func cookieValue(_ headers: HTTPHeaders, _ name: String) -> String? {
    headers[.setCookie].lazy.compactMap { header -> String? in
        guard header.hasPrefix(name + "=") else { return nil }
        return String(header.dropFirst(name.count + 1).prefix { $0 != ";" })
    }.first
}

/// Signs in through the test-only route and returns same-origin headers with the session cookie.
func testLogin(_ app: Application, subject: String = "sub-1", name: String = "Anna") async throws -> HTTPHeaders {
    var headers = HTTPHeaders.sameOrigin
    try await app.testing().test(.GET, "_test/login/\(subject)?name=\(name)", headers: [:]) { res async in
        #expect(res.status == .ok)
        if let cookie = cookieValue(res.headers, "cookswifty_session") {
            headers.replaceOrAdd(name: .cookie, value: "cookswifty_session=\(cookie)")
        }
    }
    return headers
}
