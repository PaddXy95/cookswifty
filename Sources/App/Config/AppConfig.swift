import Foundation
import OIDCKit

/// A configuration problem found at startup; the message is printed and the process exits.
enum ConfigError: Error, Equatable, CustomStringConvertible {
    /// A required environment variable is not set.
    case missing(String)
    /// A variable is set to something unusable.
    case invalid(String)

    /// The message for the operator.
    var description: String {
        switch self {
        case .missing(let name): "Missing environment variable: \(name)"
        case .invalid(let message): message
        }
    }
}

/// The language of the whole instance (`APP_LANGUAGE`).
enum Language: String, Sendable {
    case de, en
}

/// Settings read once from the environment (spec „Betrieb“, „Accounts und Zugang“).
struct AppConfig: Sendable {
    var databasePath: String
    /// Holds images and the generated server key.
    var dataDirectory: String
    var host: String
    var port: Int
    /// The address in the browser; its origin is the only one accepted for state-changing requests.
    var publicURL: URL
    /// `publicURL` as normalized origin.
    var publicOrigin: String
    var language: Language
    var oidc: OIDCConfig
    /// `sub` values that are always admins.
    var adminSubjects: Set<String>
    var tokenKey: String?
    var tokenKeyFile: String?
    /// Whether cookies get the `Secure` flag (`PUBLIC_URL` uses HTTPS).
    var sessionCookieSecure: Bool
    /// Subject of the development login (`/dev/login`), only used in the development environment.
    var devLoginSubject: String?
    /// The generated key file; `nil` gives a random key (tests).
    var tokenKeyDefaultFile: String?

    /// Reads the configuration.
    /// - Parameter env: The process environment.
    /// - Returns: The configuration.
    /// - Throws: `ConfigError` for missing or invalid values.
    static func fromEnvironment(_ env: [String: String]) throws -> AppConfig {
        /// The trimmed value of a variable; nil when unset or blank.
        func value(_ key: String) -> String? {
            guard let raw = env[key]?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
            return raw
        }
        /// The value of a required variable.
        func required(_ key: String) throws -> String {
            guard let found = value(key) else { throw ConfigError.missing(key) }
            return found
        }

        let databasePath = value("DATABASE_PATH") ?? "/data/cookswifty.sqlite"
        let dataDirectory = value("DATA_DIR") ?? URL(fileURLWithPath: databasePath).deletingLastPathComponent().path
        guard let port = Int(value("PORT") ?? "8080") else { throw ConfigError.invalid("PORT must be a number") }

        let publicURL = try parsePublicURL(try required("PUBLIC_URL"))
        let language: Language
        switch value("APP_LANGUAGE") ?? "de" {
        case "de": language = .de
        case "en": language = .en
        default: throw ConfigError.invalid("APP_LANGUAGE must be de or en")
        }

        let secret: String
        if let direct = value("OIDC_CLIENT_SECRET") {
            secret = direct
        } else if let file = value("OIDC_CLIENT_SECRET_FILE") {
            guard let data = FileManager.default.contents(atPath: file),
                  let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else {
                throw ConfigError.invalid("OIDC_CLIENT_SECRET_FILE: cannot read \(file)")
            }
            secret = text
        } else {
            throw ConfigError.missing("OIDC_CLIENT_SECRET")
        }

        let scopes = (value("OIDC_SCOPES") ?? "openid profile email")
            .split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
        guard scopes.contains("openid") else { throw ConfigError.invalid("OIDC_SCOPES must contain openid") }
        let forceReauth = ["true", "1"].contains(value("OIDC_FORCE_REAUTH")?.lowercased() ?? "")

        let oidc = OIDCConfig(issuer: try required("OIDC_ISSUER"), clientID: try required("OIDC_CLIENT_ID"),
                              clientSecret: secret, redirectURL: publicURL.appendingPathComponent("auth/callback"),
                              displayName: value("OIDC_NAME") ?? "SSO", scopes: scopes,
                              extraAuthorizationParameters: forceReauth ? ["prompt": "login"] : [:])
        let adminSubjects = Set((value("ADMIN_SUBJECTS") ?? "").split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })

        return AppConfig(databasePath: databasePath, dataDirectory: dataDirectory, host: value("HOST") ?? "0.0.0.0",
                         port: port, publicURL: publicURL, publicOrigin: normalizedOrigin(publicURL.absoluteString),
                         language: language, oidc: oidc, adminSubjects: adminSubjects, tokenKey: value("TOKEN_KEY"),
                         tokenKeyFile: value("TOKEN_KEY_FILE"), sessionCookieSecure: publicURL.scheme == "https",
                         devLoginSubject: value("DEV_LOGIN_SUBJECT"),
                         tokenKeyDefaultFile: URL(fileURLWithPath: dataDirectory).appendingPathComponent("token.key").path)
    }

    /// Checks `PUBLIC_URL`: http(s), a host, optional port, no path, query or fragment.
    /// - Parameter raw: The value.
    /// - Returns: `scheme://host[:port]` in lower case, without a trailing slash.
    /// - Throws: `ConfigError.invalid` for anything else.
    static func parsePublicURL(_ raw: String) throws -> URL {
        let invalid = ConfigError.invalid("PUBLIC_URL must look like https://recipes.example.org (no path)")
        guard let components = URLComponents(string: raw), let scheme = components.scheme?.lowercased(),
              ["http", "https"].contains(scheme), let host = components.host?.lowercased(), !host.isEmpty,
              components.path.isEmpty || components.path == "/", components.query == nil, components.fragment == nil,
              components.user == nil else { throw invalid }
        var clean = URLComponents()
        clean.scheme = scheme
        clean.host = host
        clean.port = components.port
        guard let url = clean.url else { throw invalid }
        return url
    }

    /// The test configuration: in-memory database, a fresh data folder, German, the OIDCKit test provider.
    static var testing: AppConfig {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("cookswifty-\(UUID().uuidString)")
        let publicURL = URL(string: "http://localhost:8080")!
        return AppConfig(databasePath: ":memory:", dataDirectory: directory.path, host: "127.0.0.1", port: 8080,
                         publicURL: publicURL, publicOrigin: "http://localhost:8080", language: .de,
                         oidc: OIDCConfig(issuer: "https://id.example.test", clientID: "oidckit", clientSecret: "secret",
                                          redirectURL: URL(string: "http://localhost:8080/auth/callback")!),
                         adminSubjects: [], tokenKey: nil, tokenKeyFile: nil, sessionCookieSecure: false,
                         devLoginSubject: nil, tokenKeyDefaultFile: nil)
    }
}
