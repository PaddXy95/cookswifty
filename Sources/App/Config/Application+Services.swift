import OIDCKit
import Vapor

extension Application {
    private struct AppConfigKey: StorageKey { typealias Value = AppConfig }
    private struct TokenCipherKey: StorageKey { typealias Value = TokenCipher }
    private struct OIDCProviderKey: StorageKey { typealias Value = any OIDCProvider }

    /// The configuration passed to `configure` (reading it earlier is a programming error and crashes).
    var appConfig: AppConfig {
        get {
            guard let config = storage[AppConfigKey.self] else { fatalError("AppConfig not configured") }
            return config
        }
        set { storage[AppConfigKey.self] = newValue }
    }

    /// Seals the OIDC flow cookie.
    var tokenCipher: TokenCipher {
        get {
            guard let cipher = storage[TokenCipherKey.self] else { fatalError("TokenCipher not configured") }
            return cipher
        }
        set { storage[TokenCipherKey.self] = newValue }
    }

    /// The OIDC provider (live, or a fake in tests).
    var oidcProvider: any OIDCProvider {
        get {
            guard let provider = storage[OIDCProviderKey.self] else { fatalError("OIDC provider not configured") }
            return provider
        }
        set { storage[OIDCProviderKey.self] = newValue }
    }
}
