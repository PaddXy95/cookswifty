# OIDCKit – OIDC-Package Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ein eigenständiges Swift-Package `OIDCKit`, das den allgemeinen OIDC-Teil aus WatchSwifty (Discovery, JWKS,
Token-Tausch, ID-Token-Prüfung, PKCE, Flow-Cookie, Verschlüsselung) als öffentliche API anbietet, plus ein
Test-Produkt `OIDCKitTesting` mit Fakes.

**Architecture:** Der Code aus WatchSwifty `Sources/App/Auth/OIDC/` und `Sources/App/Auth/TokenCipher.swift` wird in
ein neues Repo kopiert, `public` gemacht und von allem App-Spezifischen gelöst (User, AppSettings, Seiten,
deutsche UI-Texte, Klartext-Altbestand, festes Flow-Intent). Die vorhandenen WatchSwifty-Tests ziehen mit und sind
die Abnahme. WatchSwifty selbst wird **nicht** geändert.

**Tech Stack:** Swift 6.3 (Swift-6-Sprachmodus), Vapor 4, JWTKit 5, swift-crypto, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-20-recipe-app-design.md` (Teil 1). Dies ist Plan 1 von 4; danach folgen
CookSwifty-Grundgerüst (Login, Rezepte, Web, Docker/CI), Import, App-API – je eigener Plan im CookSwifty-Repo.

## Global Constraints

- Repo: `~/Developer/OIDCKit`, GitHub `PaddXy95/OIDCKit`, **öffentlich**, MIT-Lizenz (Text wie WatchSwifty `LICENSE`,
  Copyright 2026 PaddXy95). Branches `dev`/`main` wie WatchSwifty; Arbeit auf `dev` bzw. Feature-Branches davon.
- `swift-tools-version:6.3`, `platforms: [.macOS(.v14)]`.
- Abhängigkeiten **nur**: `vapor` from `4.122.3`, `jwt-kit` from `5.8.0`, `swift-crypto` from `5.1.1`, `swift-nio`
  from `2.101.0` (für `NIOCore`, `NIOConcurrencyHelpers`). Kein Fluent, kein Elementary.
- Upcoming Features in allen Targets: `ExistentialAny`, `InternalImportsByDefault`, `MemberImportVisibility`,
  `InferIsolatedConformances`, `ImmutableWeakCaptures` (Block `swiftSettings` aus WatchSwifty `Package.swift`).
  Folge von `InternalImportsByDefault`: Module, deren Typen in öffentlichen Signaturen vorkommen, mit `public import`.
- Produkte: Library `OIDCKit` (Target `OIDCKit`), Library `OIDCKitTesting` (Target `OIDCKitTesting`, hängt von
  `OIDCKit` ab). Test-Target `OIDCKitTests` hängt von beiden ab.
- Jede öffentliche Deklaration hat einen Doc-Kommentar (Stil wie WatchSwifty: Satz, `- Parameters:`, `- Returns:`,
  `- Throws:`). Code, Kommentare, Fehler- und Log-Texte **Englisch**; README/CHANGELOG Englisch.
- Commits: Englische Conventional Commits, Abschlusszeile `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Verhalten aus WatchSwifty bleibt gleich (Werte: Discovery-Cache 86 400 s, JWKS-Neuladen frühestens nach 60 s,
  Token-Leeway 60 s, Flow-Cookie 600 s, Transport-Timeout 10 s, erlaubte Algorithmen RS/PS/ES 256/384/512 + EdDSA).
- Push zu GitHub, Repo-Anlage und Tag nur nach ausdrücklichem Ja des Nutzers (Task 7).

## Review Focus

1. **Zusätzliche Authorization-Parameter überschreiben Kernparameter** (`state`, `nonce`, `redirect_uri`, …): erwartet
   wird, dass die Kernparameter immer gewinnen → Test in Task 5.
2. **Flow-Cookie eines anderen `Extra`-Typs oder alter WatchSwifty-Form** wird geöffnet: erwartet `nil`, kein Absturz
   → Test in Task 6.
3. **Unverschlüsselter Wert ohne Präfix** an `TokenCipher.open`: erwartet `nil` (im Package kein Klartext-Altbestand)
   → Test in Task 2.
4. **Schlüssel aus Datei mit Zeilenumbruch / falscher Länge**: Zeilenumbruch wird akzeptiert, falsche Länge nennt die
   Quelle → Tests in Task 2.
5. **Issuer mit/ohne abschließendem Slash** in Config vs. Discovery: Discovery wird gefunden, `matchesIssuer` stimmt,
   die Token-Prüfung bleibt streng → Tests in Task 3 und 5 (aus WatchSwifty übernommen).

---

### Task 1: Repo-Gerüst, Base64URL und PKCE

**Files:**
- Create: `Package.swift`, `LICENSE`, `README.md`, `CHANGELOG.md`, `CLAUDE.md`, `.gitignore`,
  `.github/workflows/test.yml`
- Create: `Sources/OIDCKit/PKCE.swift`, `Sources/OIDCKitTesting/OIDCKitTesting.swift` (leer bis auf Modul-Import,
  damit das Target baut)
- Test: `Tests/OIDCKitTests/PKCETests.swift`

**Interfaces:**
- Produces:
  - `public func base64URL(_ data: Data) -> String`
  - `public func base64URLDecoded(_ text: some StringProtocol) -> Data?`
  - `public enum PKCE { public static func challenge(for verifier: String) -> String; public static func randomToken() -> String }`
    (`randomToken`: 32 sichere Zufallsbytes, Base64URL, 43 Zeichen – aus `OIDCController.randomToken`)

- [ ] **Step 1:** `git init` in `~/Developer/OIDCKit`, Branch `main` mit leerem Initial-Commit, dann `dev`. `Package.swift`
  laut Global Constraints, `.gitignore` (`.build/`, `.swiftpm/`, `*.xcodeproj` nicht nötig), `LICENSE`, `README.md`
  (Zweck, Installation per SPM, Minimalbeispiel folgt in Task 7), `CHANGELOG.md` mit `## [Unreleased]`,
  `CLAUDE.md` (Zweck, Befehle `swift build`/`swift test`, Global Constraints dieses Plans, Git-Workflow wie
  WatchSwifty `CLAUDE.md` „Git workflow“), Workflow `test.yml`: bei `push` und `pull_request` → `swift test` im
  Container `swift:6.4-noble` (wie WatchSwifty `.github/workflows/docker.yml`, Job „test“).

- [ ] **Step 2: Write the failing test** `PKCETests`

```swift
@Test func rfc7636AppendixBVector() {
    #expect(PKCE.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
            == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
}
@Test func randomTokenIs43Base64URLCharsAndUnique() {
    let a = PKCE.randomToken(), b = PKCE.randomToken()
    #expect(a.count == 43 && a != b)
    #expect(a.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
}
@Test func base64URLRoundTripWithoutPadding() {
    let data = Data([0xfb, 0xff, 0x00, 0x01])
    #expect(!base64URL(data).contains("=") && base64URLDecoded(base64URL(data)) == data)
}
```

- [ ] **Step 3:** `swift test` → FAIL (Symbole fehlen).
- [ ] **Step 4:** `Sources/OIDCKit/PKCE.swift` implementieren (Bodies aus WatchSwifty `Sources/App/API/PKCE.swift`
  und `OIDCController.randomToken`).
- [ ] **Step 5:** `swift test` → PASS.
- [ ] **Step 6: Commit** `chore: scaffold OIDCKit package with PKCE helpers`

### Task 2: TokenCipher und Schlüssel laden

**Files:**
- Create: `Sources/OIDCKit/TokenCipher.swift`
- Test: `Tests/OIDCKitTests/TokenCipherTests.swift`

**Interfaces:**
- Produces:
  - `public struct TokenCipher: Sendable { public static let prefix = "enc:v1:"; public init(key: SymmetricKey); public func seal(_ value: String) throws -> String; public func open(_ stored: String?) -> String? }`
  - `public enum TokenKeyLoader { public static func load(key: String?, file: String?, defaultFile: String?, logger: Logger) throws -> SymmetricKey }`
    – Reihenfolge `key` → `file` → `defaultFile` (lesen oder mit Modus 0600 erzeugen, Notice-Log) → bei
    `defaultFile == nil` zufälliger Schlüssel (Tests).
  - `public struct TokenKeyError: Error, Equatable, CustomStringConvertible { public let message: String }`

Abweichungen zu WatchSwifty: `open` gibt für Werte **ohne** Präfix `nil` zurück; `databasePath` wird zu
`defaultFile` (WatchSwifty übergibt später den Pfad neben der DB); `encryptStoredTokens` bleibt in WatchSwifty;
`ConfigError` wird `TokenKeyError`.

- [ ] **Step 1: Write the failing tests** – aus WatchSwifty `Tests/AppTests/TokenCipherTests.swift` übernehmen:
  `sealOpenRoundTrip`, `openWithWrongKeyIsNil`, `keyFromEnvironmentValue`, `keyFromFile`,
  `generatedKeyFileIsReused` (mit `defaultFile` in einem temporären Ordner). `openLegacyPlaintext` ersetzen durch:

```swift
@Test func unprefixedValueIsNil() { #expect(cipher.open("plain-token") == nil) }
@Test func emptyAndNilAreNil() { #expect(cipher.open("") == nil && cipher.open(nil) == nil) }
@Test func keyWithTrailingNewlineAccepted() throws { _ = try TokenKeyLoader.load(key: base64Key32 + "\n", file: nil, defaultFile: nil, logger: logger) }
@Test func wrongLengthNamesTheSource() {
    #expect(throws: TokenKeyError.self) { try TokenKeyLoader.load(key: "c2hvcnQ=", file: nil, defaultFile: nil, logger: logger) }
    // message contains "TOKEN_KEY"
}
@Test func generatedKeyFileHasMode0600() throws { /* attributes[.posixPermissions] == 0o600 */ }
@Test func noSourceGivesRandomKey() throws { /* two loads with all nil give different keys */ }
```

- [ ] **Step 2:** `swift test --filter TokenCipherTests` → FAIL.
- [ ] **Step 3:** Implementieren (Vorlage WatchSwifty `Sources/App/Auth/TokenCipher.swift`, englische Texte:
  `"\(source): expected 32 bytes as Base64 (e.g. openssl rand -base64 32)."`).
- [ ] **Step 4:** `swift test --filter TokenCipherTests` → PASS.
- [ ] **Step 5: Commit** `feat: add TokenCipher and key loading`

### Task 3: Grundtypen – Identity, Error, Config, Discovery

**Files:**
- Create: `Sources/OIDCKit/OIDCIdentity.swift` (Identity + Error), `Sources/OIDCKit/OIDCConfig.swift`,
  `Sources/OIDCKit/OIDCDiscovery.swift` (Discovery + `OIDCCheck`)
- Test: `Tests/OIDCKitTests/OIDCConfigTests.swift`

**Interfaces:**
- Produces:
  - `public struct OIDCIdentity: Codable, Sendable, Equatable { issuer, subject: String; preferredUsername, email, name: String? }` (memberwise `public init`)
  - `public enum OIDCError: Error, Equatable { case unreachable, denied, failed(logReason: String), symmetricSigning, misconfigured(logReason: String), unknownKey(kid: String?); public var logDescription: String }`
    – **ohne** `message(name:)` und `adminDescription(name:)` (UI-Texte macht die App). `logDescription` und alle
    `logReason`-Texte Englisch.
  - `public struct OIDCConfig: Sendable, Equatable { issuer, clientID, clientSecret: String; redirectURL: URL; displayName: String = "SSO"; scopes: [String] = ["openid", "profile", "email"]; extraAuthorizationParameters: [String: String] = [:]; public var canonicalOrigin: String; public func matchesIssuer(_ stored: String?) -> Bool; public static func trimmed(_ issuer: String) -> String }` (öffentlicher Init mit diesen Defaults)
  - `public func normalizedOrigin(_ origin: String) -> String` (trimmt Leerzeichen, lowercased, entfernt
    abschließende `/` – Body aus `OriginCheckMiddleware.normalizeOrigin`)
  - `public struct OIDCDiscovery: Decodable, Sendable` (Felder wie WatchSwifty), `public struct OIDCCheck: Equatable, Sendable { issuer: String; keyCount: Int }`

- [ ] **Step 1: Write the failing tests**

```swift
@Test func canonicalOriginKeepsPortAndLowercases() {
    #expect(config("HTTP://LocalHost:8080/auth/callback").canonicalOrigin == "http://localhost:8080")
}
@Test func canonicalOriginWithoutPort() {
    #expect(config("https://rezepte.example.org/auth/callback").canonicalOrigin == "https://rezepte.example.org")
}
@Test func matchesIssuerIgnoresTrailingSlash() {
    let c = config(issuer: "https://id.example.test/")
    #expect(c.matchesIssuer("https://id.example.test") && !c.matchesIssuer(nil) && !c.matchesIssuer("https://other"))
}
@Test func defaultScopes() { #expect(config().scopes == ["openid", "profile", "email"]) }
@Test func identityRoundTripsThroughJSON() throws { /* encode/decode equal */ }
```

- [ ] **Step 2:** `swift test --filter OIDCConfigTests` → FAIL.
- [ ] **Step 3:** Typen implementieren (Vorlagen `OIDCIdentity.swift`, `OIDCConfig.swift`, `OIDCProvider.swift`
  in WatchSwifty).
- [ ] **Step 4:** `swift test --filter OIDCConfigTests` → PASS.
- [ ] **Step 5: Commit** `feat: add identity, error, config and discovery types`

### Task 4: Schlüssel und ID-Token-Prüfung, Test-Schlüssel

**Files:**
- Create: `Sources/OIDCKit/OIDCTokenValidator.swift` (`OIDCKeySet` + `OIDCTokenValidator`)
- Create: `Sources/OIDCKitTesting/OIDCTestKeys.swift`
- Test: `Tests/OIDCKitTests/OIDCTokenValidatorTests.swift`

**Interfaces:**
- Consumes: `OIDCIdentity`, `OIDCError`, `base64URLDecoded` (Tasks 1, 3)
- Produces:
  - `public struct OIDCKeySet: Sendable { public let keys: JWTKeyCollection; public let keyIDs: Set<String>; public var keyCount: Int; public static func from(jwks data: Data) async throws -> OIDCKeySet }`
    (lokale `kid` für Schlüssel ohne `kid`: `"_oidckit_\(index)"`)
  - `public struct OIDCTokenValidator: Sendable { public init(); public static let allowedAlgorithms: Set<String>; public static let leeway: TimeInterval; public func validate(_ idToken: String, keys: OIDCKeySet, issuer: String, clientID: String, nonce: String, now: Date) async throws -> OIDCIdentity }`
  - In `OIDCKitTesting`: `public enum OIDCTestKeys` mit `issuer = "https://id.example.test"`, `clientID = "oidckit"`,
    `Pair`, `es256(kid:)`, `rs256(kid:)`, `verifier(_ jwks:)`, `token(_:with:)`; `public struct TestIDToken: JWTPayload`
    – alles aus WatchSwifty `Tests/AppTests/Support/OIDCTestKeys.swift`, `public` gemacht.

- [ ] **Step 1: Write the failing tests** – WatchSwifty `Tests/AppTests/OIDCTokenValidatorTests.swift` übernehmen
  (alle 24 Tests bis `optionalClaimsMayBeMissing`); `errorMessagesUseTheName` entfällt (UI-Texte nicht im Package).
  Import `@testable import App` → `import OIDCKit` und `import OIDCKitTesting`.
- [ ] **Step 2:** `swift test --filter OIDCTokenValidatorTests` → FAIL.
- [ ] **Step 3:** Implementieren (Vorlage WatchSwifty `OIDCTokenValidator.swift`, Log-Gründe Englisch).
- [ ] **Step 4:** `swift test --filter OIDCTokenValidatorTests` → PASS.
- [ ] **Step 5: Commit** `feat: add ID token validation and test keys`

### Task 5: Transport und LiveOIDCProvider

**Files:**
- Create: `Sources/OIDCKit/OIDCProvider.swift` (Protokolle `OIDCProvider`, `OIDCTransport`, `VaporOIDCTransport`,
  `formEncode`), `Sources/OIDCKit/LiveOIDCProvider.swift`
- Create: `Sources/OIDCKitTesting/FakeOIDCTransport.swift` (inkl. `TestClock`)
- Test: `Tests/OIDCKitTests/LiveOIDCProviderTests.swift`

**Interfaces:**
- Consumes: Tasks 3, 4
- Produces:
  - `public protocol OIDCProvider: Sendable` mit `authorizationURL(state:nonce:codeChallenge:)`,
    `exchange(code:codeVerifier:nonce:)`, `discoveredIssuer()`, `check()` – Signaturen wie WatchSwifty.
  - `public protocol OIDCTransport: Sendable`, `public struct VaporOIDCTransport: OIDCTransport { public init(client: any Client); public static let timeout: TimeAmount }`
  - `public func formEncode(_ value: String) -> String`
  - `public actor LiveOIDCProvider: OIDCProvider { public init(config: OIDCConfig, transport: any OIDCTransport, logger: Logger, now: @escaping @Sendable () -> Date = { .now }) }`
  - In `OIDCKitTesting`: `public final class FakeOIDCTransport` (mit `discoveryURL`, `jwksURL`, `tokenURL`,
    `discovery(authMethods:)`, `set(_:status:json:)`, `setUnreachable(_:)`, `requests`), `public final class TestClock`
    – aus WatchSwifty `Tests/AppTests/Support/FakeOIDCTransport.swift`.

Neu gegenüber WatchSwifty: `authorizationURL` nimmt `scope` aus `config.scopes.joined(separator: " ")` und hängt
`config.extraAuthorizationParameters` an; Schlüssel, die schon ein Kernparameter sind (`response_type`, `scope`,
`client_id`, `redirect_uri`, `state`, `nonce`, `code_challenge`, `code_challenge_method`), werden ignoriert.
Zusätzliche Parameter in sortierter Schlüsselreihenfolge, damit die URL deterministisch ist.

- [ ] **Step 1: Write the failing tests** – WatchSwifty `Tests/AppTests/LiveOIDCProviderTests.swift` übernehmen (alle
  16 Tests; `AppConfig.testingOIDC.oidc!` ersetzen durch eine lokale `OIDCConfig(issuer: OIDCTestKeys.issuer,
  clientID: OIDCTestKeys.clientID, clientSecret: "secret", redirectURL: URL(string: "http://localhost:8080/auth/callback")!)`).
  Dazu neu:

```swift
@Test func authorizationURLUsesConfiguredScopes() async throws {
    // config.scopes = ["openid", "profile"] → query["scope"] == "openid profile"
}
@Test func authorizationURLAddsExtraParameters() async throws {
    // extraAuthorizationParameters = ["prompt": "login"] → query["prompt"] == "login"
}
@Test func extraParametersCannotOverrideCoreParameters() async throws {
    // extra = ["state": "evil", "redirect_uri": "https://evil.example"] →
    // query["state"] == "s1", query["redirect_uri"] == config.redirectURL.absoluteString,
    // and "state" appears exactly once in url.query
}
```

- [ ] **Step 2:** `swift test --filter LiveOIDCProviderTests` → FAIL.
- [ ] **Step 3:** Implementieren (Vorlagen `OIDCProvider.swift`, `LiveOIDCProvider.swift`; Log-Gründe Englisch).
- [ ] **Step 4:** `swift test --filter LiveOIDCProviderTests` → PASS.
- [ ] **Step 5: Commit** `feat: add OIDC provider with discovery, JWKS and token exchange`

### Task 6: Generisches Flow-Cookie und Replay-Schutz

**Files:**
- Create: `Sources/OIDCKit/OIDCFlowCookie.swift`
- Test: `Tests/OIDCKitTests/OIDCFlowCookieTests.swift`

**Interfaces:**
- Consumes: `TokenCipher` (Task 2), `OIDCIdentity` (Task 3)
- Produces:
  - `public struct OIDCFlowCookie<Extra: Codable & Sendable>: Codable, Sendable { public static var lifetime: TimeInterval { 600 }; public var state, nonce, verifier: String; public var startedAt: Date; public var returnTo: String?; public var pending: OIDCIdentity?; public var pendingAt: Date?; public var extra: Extra; public init(state: String, nonce: String, verifier: String, startedAt: Date, returnTo: String? = nil, extra: Extra) }`
  - `public func seal(_ cipher: TokenCipher) throws -> String`
  - `public static func open(_ value: String?, cipher: TokenCipher, now: Date) -> OIDCFlowCookie?` (Regeln wie
    WatchSwifty: Präfix Pflicht, 600 s ab `max(startedAt, pendingAt)`, Start höchstens 60 s in der Zukunft)
  - `public func cookie(_ cipher: TokenCipher, path: String, secure: Bool) throws -> HTTPCookies.Value` (HttpOnly,
    SameSite=Lax, maxAge 600)
  - `public static func expired(path: String) -> HTTPCookies.Value`
  - `public struct OIDCNoExtra: Codable, Sendable, Equatable { public init() }` (für Apps ohne eigenen Teil)
  - `public actor OIDCUsedStates { public init(); public func consume(_ state: String, now: Date = .now) -> Bool }`

- [ ] **Step 1: Write the failing tests** – WatchSwifty `Tests/AppTests/OIDCFlowCookieTests.swift` übernehmen
  (`roundTrip`, `tamperedCookieRejected`, `plaintextCookieRejected`, `oldCookieRejected`,
  `parkedIdentityExtendsTheWindow`, `otherKeyRejected`, `cookieAttributes` mit `path: "/auth"`), `intent: .login`
  durch ein Test-`Extra` ersetzen (`struct Intent: Codable, Sendable { var kind: String }`). Dazu neu:

```swift
@Test func extraRoundTrips() throws { /* extra.kind == "link" after seal/open */ }
@Test func cookieOfOtherExtraTypeIsNil() throws {
    // sealed as OIDCFlowCookie<Intent>, opened as OIDCFlowCookie<Other> (Other has a required field "x") → nil
}
@Test func startFarInFutureRejected() throws { /* startedAt = now + 120 → nil */ }
@Test func usedStateConsumedOnce() async {
    let used = OIDCUsedStates()
    #expect(await used.consume("s", now: t0) && !(await used.consume("s", now: t0 + 10)))
    #expect(await used.consume("s", now: t0 + 601))   // forgotten after the lifetime
}
@Test func expiredCookieDeletes() { /* maxAge == 0, path matches */ }
```

- [ ] **Step 2:** `swift test --filter OIDCFlowCookieTests` → FAIL.
- [ ] **Step 3:** Implementieren (Vorlage WatchSwifty `OIDCFlowCookie.swift`; `intent`, `userID`, `linkToken`,
  `inviteToken` entfallen zugunsten von `extra`; Cookie-Name gibt die App beim Setzen selbst an).
- [ ] **Step 4:** `swift test --filter OIDCFlowCookieTests` → PASS.
- [ ] **Step 5: Commit** `feat: add generic flow cookie and replay protection`

### Task 7: FakeOIDCProvider, Doku, erste Version

**Files:**
- Create: `Sources/OIDCKitTesting/FakeOIDCProvider.swift`
- Modify: `README.md`, `CHANGELOG.md`
- Test: `Tests/OIDCKitTests/FakeOIDCProviderTests.swift`

**Interfaces:**
- Consumes: alles vorher
- Produces (in `OIDCKitTesting`):
  - `public final class FakeOIDCProvider: OIDCProvider, @unchecked Sendable` mit `identity`, `error`, `startError`,
    `issuer`, `lastState`, `lastNonce`, `lastChallenge`, `exchanges` (aus WatchSwifty
    `Tests/AppTests/Support/FakeOIDCProvider.swift`, ohne `VaporTesting`-Import).
  - `public func oidcIdentity(_ subject: String = "sub-1", username: String? = "anna", email: String? = "anna@example.org", name: String? = "Anna") -> OIDCIdentity`

- [ ] **Step 1: Write the failing test**

```swift
@Test func fakeRecordsTheFlowAndReturnsIdentity() async throws {
    let fake = FakeOIDCProvider()
    let url = try await fake.authorizationURL(state: "s", nonce: "n", codeChallenge: "c")
    #expect(fake.lastState == "s" && fake.lastNonce == "n" && fake.lastChallenge == "c" && url.scheme != nil)
    #expect(try await fake.exchange(code: "code", codeVerifier: "v", nonce: "n") == oidcIdentity())
    #expect(fake.exchanges.count == 1)
}
@Test func fakeThrowsConfiguredError() async { /* fake.error = .denied → exchange throws .denied */ }
```

- [ ] **Step 2:** `swift test --filter FakeOIDCProviderTests` → FAIL.
- [ ] **Step 3:** `FakeOIDCProvider` implementieren.
- [ ] **Step 4:** `swift test` (ganze Suite) → PASS, keine Warnungen bei `swift build`.
- [ ] **Step 5:** README: Abschnitt „Usage“ mit dem Ablauf, den eine App baut (Start: `PKCE.randomToken()` für
  state/nonce/verifier → `OIDCFlowCookie` setzen → Redirect auf `authorizationURL`; Callback: Cookie öffnen,
  `state` vergleichen, `OIDCUsedStates.consume`, `exchange` → `OIDCIdentity`, Cookie löschen), Abschnitt „Testing“
  (`OIDCKitTesting`), Abschnitt „What is not included“ (User, Sessions, Seiten). CHANGELOG: `## [0.1.0] – <Datum>`
  mit `### Added`.
- [ ] **Step 6: Commit** `docs: describe usage and prepare 0.1.0`
- [ ] **Step 7: Nutzer fragen**, ob das öffentliche Repo `PaddXy95/OIDCKit` angelegt, `dev` und `main` gepusht und
  `v0.1.0` getaggt werden sollen. Erst nach Ja: `gh repo create PaddXy95/OIDCKit --public --source . --remote origin`,
  `git push -u origin dev`, `dev` per `--no-ff` nach `main` mergen, `git push origin main`, `git tag v0.1.0 && git push origin v0.1.0`,
  dann prüfen, dass der Workflow `test.yml` auf GitHub grün ist (`gh run list --limit 3`).
