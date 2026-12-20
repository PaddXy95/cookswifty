@testable import App
import Foundation
import OIDCKit
import Testing

@Suite("AppConfig")
struct AppConfigTests {
    let required = [
        "PUBLIC_URL": "https://rezepte.example.org/",
        "OIDC_ISSUER": "https://id.example.org",
        "OIDC_CLIENT_ID": "cookswifty",
        "OIDC_CLIENT_SECRET": "secret",
    ]

    func env(_ extra: [String: String] = [:], removing: [String] = []) -> [String: String] {
        var env = required.merging(extra) { _, new in new }
        for key in removing { env[key] = nil }
        return env
    }

    @Test func minimalEnvironmentGivesDefaults() throws {
        let config = try AppConfig.fromEnvironment(env())
        #expect(config.databasePath == "/data/cookswifty.sqlite")
        #expect(config.dataDirectory == "/data")
        #expect(config.host == "0.0.0.0")
        #expect(config.port == 8080)
        #expect(config.language == .de)
        #expect(config.publicOrigin == "https://rezepte.example.org")
        #expect(config.oidc.redirectURL.absoluteString == "https://rezepte.example.org/auth/callback")
        #expect(config.oidc.scopes == ["openid", "profile", "email"])
        #expect(config.oidc.displayName == "SSO")
        #expect(config.oidc.extraAuthorizationParameters.isEmpty)
        #expect(config.adminSubjects.isEmpty)
        #expect(config.devLoginSubject == nil)
    }

    @Test func dataDirectoryFollowsDatabasePath() throws {
        let config = try AppConfig.fromEnvironment(env(["DATABASE_PATH": "/srv/cs/db.sqlite"]))
        #expect(config.dataDirectory == "/srv/cs")
        #expect(try AppConfig.fromEnvironment(env(["DATA_DIR": "/media"])).dataDirectory == "/media")
    }

    @Test func missingPublicURLIsMissing() {
        #expect(throws: ConfigError.missing("PUBLIC_URL")) { try AppConfig.fromEnvironment(env(removing: ["PUBLIC_URL"])) }
    }

    @Test func missingOIDCValuesAreMissing() {
        #expect(throws: ConfigError.missing("OIDC_ISSUER")) { try AppConfig.fromEnvironment(env(removing: ["OIDC_ISSUER"])) }
        #expect(throws: ConfigError.missing("OIDC_CLIENT_ID")) { try AppConfig.fromEnvironment(env(removing: ["OIDC_CLIENT_ID"])) }
        #expect(throws: ConfigError.missing("OIDC_CLIENT_SECRET")) {
            try AppConfig.fromEnvironment(env(removing: ["OIDC_CLIENT_SECRET"]))
        }
    }

    @Test func publicURLWithPathIsInvalid() {
        for bad in ["https://example.org/recipes", "ftp://example.org", "example.org", "https://example.org/?x=1"] {
            #expect(throws: ConfigError.self) { try AppConfig.fromEnvironment(env(["PUBLIC_URL": bad])) }
        }
    }

    @Test func publicURLWithPortIsKept() throws {
        let config = try AppConfig.fromEnvironment(env(["PUBLIC_URL": "http://NAS.local:8090"]))
        #expect(config.publicOrigin == "http://nas.local:8090")
        #expect(config.oidc.redirectURL.absoluteString == "http://nas.local:8090/auth/callback")
        #expect(!config.sessionCookieSecure)
    }

    @Test func invalidLanguageIsInvalid() {
        #expect(throws: ConfigError.invalid("APP_LANGUAGE must be de or en")) {
            try AppConfig.fromEnvironment(env(["APP_LANGUAGE": "fr"]))
        }
    }

    @Test func englishLanguage() throws {
        #expect(try AppConfig.fromEnvironment(env(["APP_LANGUAGE": "en"])).language == .en)
    }

    @Test func scopesWithoutOpenIDAreInvalid() {
        #expect(throws: ConfigError.self) { try AppConfig.fromEnvironment(env(["OIDC_SCOPES": "profile email"])) }
    }

    @Test func scopesSplitBySpacesOrCommas() throws {
        #expect(try AppConfig.fromEnvironment(env(["OIDC_SCOPES": "openid, profile groups"])).oidc.scopes
                == ["openid", "profile", "groups"])
    }

    @Test func secretFromFile() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("secret-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("s3cret\n".utf8).write(to: file)
        let config = try AppConfig.fromEnvironment(env(["OIDC_CLIENT_SECRET_FILE": file.path], removing: ["OIDC_CLIENT_SECRET"]))
        #expect(config.oidc.clientSecret == "s3cret")
        #expect(throws: ConfigError.self) {
            try AppConfig.fromEnvironment(env(["OIDC_CLIENT_SECRET_FILE": "/nonexistent/secret"], removing: ["OIDC_CLIENT_SECRET"]))
        }
    }

    @Test func forceReauthAddsPrompt() throws {
        #expect(try AppConfig.fromEnvironment(env(["OIDC_FORCE_REAUTH": "true"])).oidc.extraAuthorizationParameters
                == ["prompt": "login"])
        #expect(try AppConfig.fromEnvironment(env(["OIDC_FORCE_REAUTH": "1"])).oidc.extraAuthorizationParameters
                == ["prompt": "login"])
    }

    @Test func adminSubjectsAreSplitAndTrimmed() throws {
        #expect(try AppConfig.fromEnvironment(env(["ADMIN_SUBJECTS": " a , b,"])).adminSubjects == ["a", "b"])
    }

    @Test func httpsPublicURLMakesCookiesSecure() throws {
        #expect(try AppConfig.fromEnvironment(env()).sessionCookieSecure)
    }

    @Test func nameAndDevLogin() throws {
        let config = try AppConfig.fromEnvironment(env(["OIDC_NAME": "Pocket ID", "DEV_LOGIN_SUBJECT": "dev"]))
        #expect(config.oidc.displayName == "Pocket ID")
        #expect(config.devLoginSubject == "dev")
    }
}
