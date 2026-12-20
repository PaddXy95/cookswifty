import Fluent
import Foundation
import OIDCKit
import Vapor

/// Sign-in through the one OIDC provider (spec „Accounts und Zugang“): `/login`, `/auth/start`, `/auth/callback`,
/// `/logout`. The flow state lives in a sealed cookie (`cookswifty_oidc`, path `/auth`), not in a session.
struct AuthController {
    static let flowCookie = "cookswifty_oidc"
    static let flowCookiePath = "/auth"
    /// Marks a redirect to the canonical address, so a proxy rewriting `Host` cannot cause a loop.
    static let canonicalMarker = "c"

    func register(on app: Application) {
        let sessioned = app.grouped(User.sessionAuthenticator())
        sessioned.get("login", use: loginPage)
        sessioned.get("auth", "start", use: start)
        sessioned.get("auth", "callback", use: callback)
        sessioned.post("logout", use: logout)
    }

    func loginPage(req: Request) async throws -> Response {
        let returnTo = req.query[String.self, at: "returnTo"].flatMap { isSafeReturnTo($0) ? $0 : nil }
        if req.auth.has(User.self) { return req.redirect(to: returnTo ?? "/", redirectType: .normal) }
        return try await page(req, status: .ok, error: nil, returnTo: returnTo)
    }

    func start(req: Request) async throws -> Response {
        let config = req.application.appConfig
        if let redirect = canonicalRedirect(req, config.publicURL) { return redirect }
        let returnTo = req.query[String.self, at: "returnTo"].flatMap { isSafeReturnTo($0) ? $0 : nil }
        let verifier = PKCE.randomToken()
        let flow = OIDCFlowCookie(state: PKCE.randomToken(), nonce: PKCE.randomToken(), verifier: verifier, startedAt: .now,
                                  returnTo: returnTo, extra: OIDCNoExtra())
        let url: URL
        do {
            url = try await req.application.oidcProvider.authorizationURL(state: flow.state, nonce: flow.nonce,
                                                                          codeChallenge: PKCE.challenge(for: verifier))
        } catch let error as OIDCError {
            return try await failure(req, error)
        }
        let response = req.redirect(to: url.absoluteString, redirectType: .normal)
        response.cookies[Self.flowCookie] = try flow.cookie(req.application.tokenCipher, path: Self.flowCookiePath,
                                                            secure: config.sessionCookieSecure)
        return response
    }

    func callback(req: Request) async throws -> Response {
        guard let flow = OIDCFlowCookie<OIDCNoExtra>.open(req.cookies[Self.flowCookie]?.string, cipher: req.application.tokenCipher,
                                                          now: .now),
              let state = req.query[String.self, at: "state"], state == flow.state,
              await req.application.oidcUsedStates.consume(flow.state) else {
            return try await page(req, status: .badRequest, error: req.texts.loginExpired)
        }
        if let error = req.query[String.self, at: "error"] {
            req.logger.notice("OIDC: provider reported \(String(error.prefix(40)).logSafe)")
            return try await failure(req, error == "access_denied" ? .denied : .failed(logReason: "provider error"))
        }
        guard let code = req.query[String.self, at: "code"], !code.isEmpty else {
            return try await page(req, status: .badRequest, error: req.texts.loginExpired)
        }
        let identity: OIDCIdentity
        do {
            identity = try await req.application.oidcProvider.exchange(code: code, codeVerifier: flow.verifier, nonce: flow.nonce)
        } catch let error as OIDCError {
            return try await failure(req, error)
        }
        let user = try await req.accounts.signIn(identity, now: .now)
        try await req.signInWithNewSession(user)
        let response = req.redirect(to: flow.returnTo ?? "/", redirectType: .normal)
        response.cookies[Self.flowCookie] = OIDCFlowCookie<OIDCNoExtra>.expired(path: Self.flowCookiePath)
        return response
    }

    func logout(req: Request) async throws -> Response {
        if let user = req.auth.get(User.self) { req.logger.info("Signed out: \(user.displayName)") }
        req.auth.logout(User.self)
        req.session.destroy()
        return req.redirect(to: "/login", redirectType: .normal)
    }

    /// The login page with an error message; the flow cookie is deleted.
    private func failure(_ req: Request, _ error: OIDCError) async throws -> Response {
        let name = req.application.appConfig.oidc.displayName
        let texts = req.texts
        req.logger.warning("OIDC sign-in failed: \(error.logDescription)")
        let (status, message): (HTTPStatus, String) = switch error {
        case .unreachable: (.serviceUnavailable, texts.providerUnreachable(name))
        case .misconfigured, .symmetricSigning: (.internalServerError, texts.providerMisconfigured(name))
        case .denied: (.forbidden, texts.loginDenied(name))
        case .failed, .unknownKey: (.badRequest, texts.loginFailed(name))
        }
        return try await page(req, status: status, error: message)
    }

    private func page(_ req: Request, status: HTTPStatus, error: String?, returnTo: String? = nil) async throws -> Response {
        let response = try await HTMLResponse(status: status, LoginPage(providerName: req.application.appConfig.oidc.displayName,
                                                                       error: error, returnTo: returnTo, texts: req.texts))
            .encodeResponse(for: req)
        if error != nil {
            response.cookies[Self.flowCookie] = OIDCFlowCookie<OIDCNoExtra>.expired(path: Self.flowCookiePath)
        }
        return response
    }

    /// A redirect of the GET to the same path on `PUBLIC_URL` when the request came in under another address (the
    /// flow cookie would otherwise be set for the wrong host); nil when already there or already redirected once.
    /// - Parameters:
    ///   - req: The request.
    ///   - publicURL: The canonical address.
    /// - Returns: The redirect, or nil.
    func canonicalRedirect(_ req: Request, _ publicURL: URL) -> Response? {
        guard !requestMatches(req, publicURL) else { return nil }
        let marker = Self.canonicalMarker + "="
        if req.url.query?.split(separator: "&").contains(where: { $0.hasPrefix(marker) }) == true {
            req.logger.warning("OIDC: request does not arrive under \(publicURL.absoluteString); the reverse proxy should pass Host (with port) or X-Forwarded-Host")
            return nil
        }
        let separator = req.url.query == nil ? "?" : "&"
        return req.redirect(to: publicURL.absoluteString + req.url.string + separator + marker + "1", redirectType: .normal)
    }

    /// Whether the request's host (`X-Forwarded-Host` or `Host`, default ports ignored) is `publicURL`'s.
    func requestMatches(_ req: Request, _ publicURL: URL) -> Bool {
        let scheme = publicURL.scheme ?? "http"
        let defaultPort = scheme == "https" ? 443 : 80
        func authority(_ host: String, _ port: Int?) -> String {
            guard let port, port != defaultPort else { return host }
            return "\(host):\(port)"
        }
        let forwarded = req.headers.first(name: "X-Forwarded-Host")?.split(separator: ",").first
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        guard var host = forwarded ?? req.headers.first(name: .host)?.lowercased(), !host.isEmpty else { return false }
        if forwarded != nil, !host.contains(":"), let port = req.headers.first(name: "X-Forwarded-Port").flatMap({ Int($0) }) {
            host += ":\(port)"
        }
        let parts = host.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard let name = parts.first, !name.isEmpty else { return false }
        return authority(String(name), parts.count > 1 ? Int(parts[1]) : nil)
            == authority(publicURL.host ?? "", publicURL.port)
    }
}

/// Whether a path may be the target after signing in: one leading `/`, no backslash, no control characters (checked per
/// Unicode scalar: CR LF is a single Character), at most 2 000 characters.
/// - Parameter path: The requested `returnTo`.
/// - Returns: Whether it is a local path.
func isSafeReturnTo(_ path: String) -> Bool {
    path.hasPrefix("/") && !path.hasPrefix("//") && !path.contains("\\") && path.count <= 2_000
        && !path.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F }
}

extension Application {
    private struct UsedStatesKey: StorageKey { typealias Value = OIDCUsedStates }

    /// Remembers used flow states, so a callback URL works only once.
    var oidcUsedStates: OIDCUsedStates {
        if let states = storage[UsedStatesKey.self] { return states }
        let states = OIDCUsedStates()
        storage[UsedStatesKey.self] = states
        return states
    }
}
