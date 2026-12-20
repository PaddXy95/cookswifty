import Fluent
import Crypto
import Foundation
import Vapor

/// One-time codes of the device sign-in: valid 60 seconds, redeemable once, only with the PKCE verifier.
actor AuthCodeStore {
    static let lifetime: TimeInterval = 60
    /// Pending codes per person; a new one replaces the oldest.
    static let maxPerUser = 5

    private struct Pending {
        let userID: UUID
        let challenge: String
        let deviceName: String
        let expiresAt: Date
    }

    private var pending: [String: Pending] = [:]

    /// A new code for a confirmed device.
    func issue(userID: UUID, challenge: String, deviceName: String, now: Date = .now) -> String {
        pending = pending.filter { $0.value.expiresAt > now }
        let own = pending.filter { $0.value.userID == userID }.sorted { $0.value.expiresAt < $1.value.expiresAt }
        for (code, _) in own.prefix(max(0, own.count - Self.maxPerUser + 1)) { pending[code] = nil }
        var generator = SystemRandomNumberGenerator()
        let code = base64URL(Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }))
        pending[code] = Pending(userID: userID, challenge: challenge, deviceName: deviceName, expiresAt: now.addingTimeInterval(Self.lifetime))
        return code
    }

    /// How many codes of a person are pending.
    func pendingCount(userID: UUID) -> Int {
        pending.values.filter { $0.userID == userID }.count
    }

    /// Voids all pending codes of a person (signed out by an admin or deleted).
    func revokeAll(userID: UUID) {
        pending = pending.filter { $0.value.userID != userID }
    }

    /// Redeems a code (it is gone afterwards, also when the check fails).
    /// - Throws: `invalid_grant` for an unknown, expired or foreign code, a wrong verifier or redirect address.
    func redeem(code: String, verifier: String, redirectURI: String, now: Date = .now, texts: Texts) throws -> (userID: UUID, deviceName: String) {
        guard let entry = pending.removeValue(forKey: code), entry.expiresAt > now,
              redirectURI == APIAuthorizeController.redirectURI, pkceChallenge(verifier) == entry.challenge else {
            throw APIError(status: .badRequest, code: "invalid_grant", message: texts.apiInvalidGrant)
        }
        return (entry.userID, entry.deviceName)
    }
}

/// The PKCE S256 challenge of a verifier.
func pkceChallenge(_ verifier: String) -> String {
    base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
}

/// Base64url without padding.
func base64URL(_ data: Data) -> String {
    data.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
}

extension Application {
    private struct AuthCodeStoreKey: StorageKey { typealias Value = AuthCodeStore }

    /// The pending one-time codes.
    var authCodes: AuthCodeStore {
        if let store = storage[AuthCodeStoreKey.self] { return store }
        let store = AuthCodeStore()
        storage[AuthCodeStoreKey.self] = store
        return store
    }
}
