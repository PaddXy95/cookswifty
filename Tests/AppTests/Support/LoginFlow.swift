@testable import App
import Foundation
import OIDCKit
import OIDCKitTesting
import Testing
import VaporTesting

/// What a simulated browser got back.
struct BrowserResult {
    let status: HTTPStatus
    let location: String?
    let body: String
    /// The request headers with the cookies the response set.
    let headers: HTTPHeaders
}

extension HTTPHeaders {
    /// These headers with one cookie set, replaced or removed.
    func settingCookie(_ name: String, _ value: String?) -> HTTPHeaders {
        var cookies = (first(name: .cookie) ?? "").split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix(name + "=") }
        if let value, !value.isEmpty { cookies.append("\(name)=\(value)") }
        var headers = self
        headers.remove(name: .cookie)
        if !cookies.isEmpty { headers.add(name: .cookie, value: cookies.joined(separator: "; ")) }
        return headers
    }

    /// These headers with the flow and session cookies a response set.
    func applying(_ response: HTTPHeaders) -> HTTPHeaders {
        var headers = self
        for name in ["cookswifty_oidc", "cookswifty_session"] {
            if let cookie = response.setCookie?[name] {
                headers = headers.settingCookie(name, cookie.string)
            }
        }
        return headers
    }
}

/// A GET as a browser makes it, keeping cookies.
func browserGet(_ app: Application, _ path: String, headers: HTTPHeaders) async throws -> BrowserResult {
    var result: BrowserResult?
    try await app.testing().test(.GET, path, headers: headers) { res async in
        result = BrowserResult(status: res.status, location: res.headers.first(name: .location), body: res.body.string,
                               headers: headers.applying(res.headers))
    }
    return try #require(result)
}

/// A form POST as a browser makes it, keeping cookies.
func browserPost(_ app: Application, _ path: String, form: [String: String], headers: HTTPHeaders) async throws -> BrowserResult {
    var result: BrowserResult?
    try await app.testing().test(.POST, path, headers: headers, beforeRequest: { req in
        try req.content.encode(form, as: .urlEncodedForm)
    }, afterResponse: { res async in
        result = BrowserResult(status: res.status, location: res.headers.first(name: .location), body: res.body.string,
                               headers: headers.applying(res.headers))
    })
    return try #require(result)
}

/// Runs `/auth/start` and, when it redirects to the provider, the callback with the state the fake saw.
func oidcFlow(_ app: Application, _ fake: FakeOIDCProvider, start: String = "/auth/start",
              headers: HTTPHeaders = .sameOrigin) async throws -> BrowserResult {
    let started = try await browserGet(app, start, headers: headers)
    guard started.status == .seeOther, started.location?.hasPrefix("https://id.example.test/authorize") == true,
          let state = fake.lastState else { return started }
    return try await browserGet(app, "/auth/callback?code=test-code&state=\(state)", headers: started.headers)
}

/// Signs in through the real OIDC flow and returns same-origin headers with the session cookie.
func login(_ app: Application, _ fake: FakeOIDCProvider, subject: String = "sub-1", name: String = "Anna") async throws -> HTTPHeaders {
    fake.identity = oidcIdentity(subject, username: name.lowercased(), name: name)
    let result = try await oidcFlow(app, fake)
    #expect(result.status == .seeOther)
    return result.headers.settingCookie("cookswifty_oidc", nil)
}
