import Fluent
import Foundation
import Vapor

/// Browser part of the device sign-in: the app opens `/api/authorize` in a system browser sheet, the person signs in as
/// usual and confirms „Gerät verbinden“ (connect device); the app receives a one-time code at its redirect address.
struct APIAuthorizeController {
    /// The only accepted redirect address (the iOS app's custom scheme).
    static let redirectURI = "dev.patmei.cookswifty:/auth"
    /// The scheme of `redirectURI`, for the consent page's Content-Security-Policy.
    static let redirectScheme = "dev.patmei.cookswifty:"

    /// Query (GET) or form (POST) parameters, named as in OAuth/PKCE.
    struct Params: Content {
        var redirect_uri: String
        var state: String
        var code_challenge: String
        var code_challenge_method: String
        var device_name: String
        /// `connect` grants the connection; anything else denies it (POST only).
        var decision: String?
    }

    func register(on app: Application) {
        let sessioned = app.grouped(User.sessionAuthenticator())
        sessioned.get("api", "authorize", use: show)
        sessioned.post("api", "authorize", use: decide)
    }

    /// The consent page; anonymous visitors go to the login first and come back here.
    func show(req: Request) async throws -> Response {
        let params = try validated(try req.query.decode(Params.self), texts: req.texts)
        guard let user = req.auth.get(User.self) else {
            return req.redirect(to: AuthRedirectMiddleware.loginPath(returningTo: req), redirectType: .normal)
        }
        return try await HTMLResponse(AuthorizePage(params: params, user: user, texts: req.texts)).encodeResponse(for: req)
    }

    /// Redirects to the app with a one-time code and `state` for `connect`, otherwise with `error=access_denied`.
    func decide(req: Request) async throws -> Response {
        let params = try validated(try req.content.decode(Params.self), texts: req.texts)
        guard let user = req.auth.get(User.self) else { return req.redirect(to: "/login", redirectType: .normal) }
        var components = URLComponents(string: Self.redirectURI)!
        if params.decision == "connect" {
            let code = await req.application.authCodes.issue(userID: try user.requireID(), challenge: params.code_challenge,
                                                             deviceName: params.device_name)
            components.queryItems = [URLQueryItem(name: "code", value: code), URLQueryItem(name: "state", value: params.state)]
            req.logger.info("Device sign-in confirmed by \(user.displayName): \(params.device_name.logSafe)")
        } else {
            components.queryItems = [URLQueryItem(name: "error", value: "access_denied"), URLQueryItem(name: "state", value: params.state)]
        }
        return req.redirect(to: components.string ?? Self.redirectURI, redirectType: .normal)
    }

    /// Accepts only the app's own redirect address and a proper PKCE challenge; never redirects on errors.
    /// - Throws: 400 with a message.
    private func validated(_ input: Params, texts: Texts) throws -> Params {
        var params = input
        params.device_name = String(String.UnicodeScalarView(input.device_name.unicodeScalars.filter {
            $0.properties.generalCategory != .control && $0.properties.generalCategory != .format
        })).trimmingCharacters(in: .whitespacesAndNewlines)
        guard params.redirect_uri == Self.redirectURI else { throw Abort(.badRequest, reason: texts.apiRedirectUnknown) }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        guard params.code_challenge_method == "S256", (43...128).contains(params.code_challenge.count),
              params.code_challenge.unicodeScalars.allSatisfy(allowed.contains),
              !params.state.isEmpty, params.state.count <= 200 else { throw Abort(.badRequest, reason: texts.apiInvalidRequest) }
        guard (1...60).contains(params.device_name.count), params.device_name.unicodeScalars.count <= 120 else { throw Abort(.badRequest, reason: texts.apiDeviceNameInvalid) }
        return params
    }
}
