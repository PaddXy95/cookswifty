# CookSwifty – Grundgerüst Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Die lauffähige Rezept-App CookSwifty ohne Import und ohne App-API: Login nur über OIDC, gemeinsame
Rezeptsammlung mit Bild, Bewertung und Kommentar pro Person, Suche, Zufall, Deutsch/Englisch, Bildschirm wach halten,
mobile Oberfläche, Admin-Benutzerliste, Docker-Image und CI wie WatchSwifty.

**Architecture:** Neues Repo nach dem Muster von WatchSwifty (Vapor 4, Fluent/SQLite, Elementary + htmx, kein
JS-Build). OIDC über das Package `OIDCKit` (`from: "0.1.0"`). Alle Regeln liegen in Services (`AccountService`,
`RecipeService`, `RatingService`, `ImageStore`), damit Plan 3 (Import) und Plan 4 (App-API) sie wiederverwenden.
Sichtbare Texte kommen aus einer Texttabelle `Texts` mit einer Instanz je Sprache.

**Tech Stack:** Swift 6.3, Vapor 4, Fluent + FluentSQLiteDriver, Elementary 0.9.0, ElementaryHTMX 0.7.0 (htmx
2.0.11 vendored), OIDCKit 0.1.0, Swift Testing, Docker, GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-12-20-recipe-app-design.md` (Teil 2, ohne „Import“ und „App-API“). Plan 2 von 4.
Vorbild-Code: WatchSwifty unter `/Users/patrickmeindl/Developer/watchswifty` (im Folgenden „WS“).

## Global Constraints

- Repo `~/Developer/cookswifty`, Branches `dev`/`main` wie WS; Arbeit auf `dev`. GitHub-Repo, Push und Tags nur nach
  ausdrücklichem Ja des Nutzers (Task 12). **Push auf `main` veröffentlicht ein Image.**
- `swift-tools-version:6.3`, `platforms: [.macOS(.v14)]`, Upcoming Features wie WS `Package.swift` (`swiftSettings`).
- Abhängigkeiten: `vapor` from 4.122.3, `fluent` from 4.13.0, `fluent-sqlite-driver` from 4.9.0, `swift-nio` from
  2.101.0, `swift-crypto` from 5.1.1, `elementary` exact 0.9.0, `elementary-htmx` exact 0.7.0 (Produkt
  `ElementaryHTMX2`), `https://github.com/PaddXy95/OIDCKit.git` from 0.1.0 (Produkte `OIDCKit`, Test: `OIDCKitTesting`).
- Sprache: Sichtbares nur über `Texts` (de **und** en). Code, Kommentare, Logs, `ConfigError`-Texte, README, `docs/`,
  CHANGELOG Englisch; Specs/Pläne Deutsch. Commits Englisch Conventional, Abschluss
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Werte aus der Spec: Session 30 Tage gleitend (2 592 000 s), Bild ≤ 10 MB (JPEG/PNG/WebP, an Magic Bytes erkannt),
  Anzeigename ≤ 80 Zeichen ohne Steuerzeichen, Sterne 1–5, Tap-Flächen ≥ 44 px, Eingabe-Schrift ≥ 16 px,
  Rezept-Grundschrift ≥ 18 px, Prüfbreiten 375 px und 768 px.
- Weitere feste Werte dieses Plans: Titel ≤ 200 Zeichen, Beschreibung ≤ 5 000, Portionen ≤ 100, Quelle ≤ 2 000
  (nur `http`/`https`), Minuten 0–10 080, je Liste ≤ 500 Einträge, je Eintrag ≤ 1 000 Zeichen, Kommentar ≤ 5 000.
- Keine `hx-boost`-Navigation (volle Seitenladungen), damit das Wake-Lock-Skript bei jedem Seitenaufruf läuft.
- Tests: Swift Testing; `withTestApp` startet die echte `configure` mit In-Memory-SQLite und `FakeOIDCProvider`.

## Review Focus

1. **Suche mit Umlauten:** „käse“ findet „Käse“, „KÄSE“ findet „Käsekuchen“ (SQLite-`LIKE` ist nur für ASCII
   case-insensitiv) → Test `searchIgnoresCaseIncludingUmlauts` in Task 5.
2. **Zwei erste Logins gleichzeitig:** genau einer wird Admin → Test `concurrentFirstLoginsMakeOneAdmin` in Task 3.
3. **Gelöschter oder abgemeldeter Account mit offenem Tab:** nächster Request landet auf `/login` (htmx:
   `HX-Redirect`) → Test `deletedUserSessionRedirectsToLogin` in Task 3, `forceLogoutEndsSessions` in Task 10.
4. **Getarnte Uploads / Pfadtricks:** `.jpg` mit HTML-Inhalt → 422, nichts gespeichert; `/images/../cookswifty.sqlite`
   und fremde Namen → 404 → Tests in Task 6.
5. **Offene Weiterleitung über `returnTo`:** `//evil.example`, `https://evil.example`, `/\evil` werden ignoriert
   → Test `returnToOnlyAcceptsLocalPaths` in Task 4.

---

### Task 1: Repo-Gerüst, Konfiguration, Test-Harness

**Files:**
- Create: `Package.swift`, `.gitignore`, `.dockerignore`, `LICENSE` (MIT, Copyright 2026 PaddXy95), `CLAUDE.md`,
  `README.md` (Platzhalter), `CHANGELOG.md` (`## [Unreleased]`), `VERSION` (`0.1.0`)
- Create: `docs/superpowers/specs/2026-12-20-recipe-app-design.md` und `docs/superpowers/plans/*.md` (Kopien aus WS)
- Create: `Sources/App/entrypoint.swift`, `Sources/App/configure.swift`, `Sources/App/routes.swift`,
  `Sources/App/Config/AppConfig.swift`, `Sources/App/Config/AppVersion.swift`, `Sources/App/Config/DataDirectory.swift`,
  `Sources/App/Config/Application+Services.swift`
- Test: `Tests/AppTests/AppConfigTests.swift`, `Tests/AppTests/HealthTests.swift`, `Tests/AppTests/Support/TestApp.swift`

**Interfaces:**
- Produces:
  - `enum ConfigError: Error, Equatable, CustomStringConvertible { case missing(String), invalid(String) }`
    (`description`: `"Missing environment variable: \(name)"` bzw. die Meldung)
  - `enum Language: String, Sendable { case de, en }`
  - `struct AppConfig: Sendable` mit `databasePath`, `dataDirectory`, `host`, `port`, `publicURL: URL`,
    `publicOrigin: String` (via `normalizedOrigin`), `language: Language`, `oidc: OIDCConfig`,
    `adminSubjects: Set<String>`, `tokenKey: String?`, `tokenKeyFile: String?`, `sessionCookieSecure: Bool`
    (= `publicURL.scheme == "https"`), `devLoginSubject: String?`;
    `static func fromEnvironment(_ env: [String: String]) throws -> AppConfig`; `static var testing: AppConfig`
  - `func configure(_ app: Application, config: AppConfig, oidcProvider: (any OIDCProvider)? = nil) async throws`
  - `extension Application { var appConfig: AppConfig; var tokenCipher: TokenCipher; var oidcProvider: any OIDCProvider }`
    (Storage-Muster WS `Config/Application+Services.swift`)
  - Tests: `func withTestApp(config: AppConfig = .testing, oidc: FakeOIDCProvider = FakeOIDCProvider(), _ test: (Application) async throws -> Void) async throws`

Umgebungsvariablen (alle getrimmt, leer = nicht gesetzt):

| Variable | Regel |
|---|---|
| `DATABASE_PATH` | Standard `/data/cookswifty.sqlite` |
| `DATA_DIR` | Standard: Ordner von `DATABASE_PATH`; Bilder unter `<DATA_DIR>/images` |
| `HOST` / `PORT` | `0.0.0.0` / `8080` |
| `PUBLIC_URL` | Pflicht; `http`/`https`, Host, optional Port, kein Pfad außer `/`, keine Query; sonst `invalid` |
| `APP_LANGUAGE` | `de` (Standard) oder `en`; sonst `invalid("APP_LANGUAGE must be de or en")` |
| `OIDC_ISSUER`, `OIDC_CLIENT_ID` | Pflicht |
| `OIDC_CLIENT_SECRET` / `OIDC_CLIENT_SECRET_FILE` | eines Pflicht; Datei-Inhalt getrimmt; Datei unlesbar → `invalid` |
| `OIDC_NAME` | Standard `SSO` |
| `OIDC_SCOPES` | Standard `openid profile email`; Trennung durch Leerzeichen oder Komma; ohne `openid` → `invalid` |
| `OIDC_FORCE_REAUTH` | `true`/`1` → `extraAuthorizationParameters = ["prompt": "login"]`; Standard aus |
| `ADMIN_SUBJECTS` | Komma-Liste von `sub`-Werten |
| `TOKEN_KEY`, `TOKEN_KEY_FILE` | an `TokenKeyLoader.load(key:file:defaultFile:logger:)`, `defaultFile` = `<DATA_DIR>/token.key` (Tests: `nil`) |
| `DEV_LOGIN_SUBJECT` | nur zusammen mit Vapor-Umgebung `development` wirksam (Task 4) |

Redirect-URL des OIDC-Clients: `<PUBLIC_URL ohne abschließendes />/auth/callback`.
`AppConfig.testing`: `:memory:`, Daten-Ordner eindeutig unter `FileManager.default.temporaryDirectory`,
`PUBLIC_URL` `http://localhost:8080`, `de`, `OIDCConfig(issuer: OIDCTestKeys.issuer, clientID: OIDCTestKeys.clientID, clientSecret: "secret", redirectURL: http://localhost:8080/auth/callback)`, keine Admin-Subjects.

- [ ] **Step 1:** `git init -b main`, leerer Commit, `git switch -c dev`; Dateien laut Liste; `Package.swift` mit
  Targets `App` (executable) und `AppTests` (deps `App`, `VaporTesting`, `OIDCKitTesting`). `CLAUDE.md` nach WS-Vorbild
  gekürzt: Projekt, Sprachen (UI de/en nur über `Texts`, Rest Englisch, Specs/Pläne Deutsch), Befehle (`swift build`,
  `swift test`, Start mit `DATABASE_PATH=./dev.sqlite PUBLIC_URL=http://localhost:8080 OIDC_… swift run App serve`),
  Architektur (zwei Eingänge, Services, `Texts`), Git-Workflow und Releases wie WS.
- [ ] **Step 2: Failing tests** `AppConfigTests`:
  `minimalEnvironmentGivesDefaults` (nur Pflichtwerte → Pfad, Port, `de`, Scopes, Redirect-URL
  `https://rezepte.example.org/auth/callback` aus `PUBLIC_URL=https://rezepte.example.org/`),
  `missingPublicURLIsMissing` (`== .missing("PUBLIC_URL")`), `publicURLWithPathIsInvalid`,
  `invalidLanguageIsInvalid`, `scopesWithoutOpenIDAreInvalid`, `secretFromFile` (Datei mit `"s3cret\n"` → `"s3cret"`),
  `forceReauthAddsPrompt`, `adminSubjectsAreSplitAndTrimmed` (`" a , b,"` → `["a","b"]`),
  `httpsPublicURLMakesCookiesSecure`. `HealthTests`: `healthzSaysOK` (GET `/healthz` → 200 `ok`),
  `versionIsJSON` (GET `/version` → `{"version":"dev",…}`).
- [ ] **Step 3:** `swift test` → FAIL (Typen fehlen).
- [ ] **Step 4:** Implementieren. `entrypoint.swift` wie WS (ohne TMDB): `ConfigError` → stderr, `exit(1)`.
  `configure`: Config + `TokenCipher` + Provider (`oidcProvider ?? LiveOIDCProvider(config: config.oidc, transport: VaporOIDCTransport(client: app.client), logger: app.logger)`) ablegen,
  `checkDataDirectory`, Datenbank, Migrationsliste (leer), `routes(app)`, `autoMigrate()`. Routen `/healthz`, `/version`
  (`AppVersion` aus `APP_VERSION`/`GIT_COMMIT`, wie WS).
- [ ] **Step 5:** `swift test` → PASS.
- [ ] **Step 6: Commit** `chore: scaffold CookSwifty with configuration and test harness`

### Task 2: Texte, Layout, Fehlerseiten, Sicherheits-Header

**Files:**
- Create: `Sources/App/Web/Texts.swift`, `Sources/App/Web/Texts+de.swift`, `Sources/App/Web/Texts+en.swift`
- Create: `Sources/App/Web/Layout.swift`, `HTMLResponse.swift`, `HTMX.swift`, `AssetVersion.swift`,
  `HTMLErrorMiddleware.swift`, `FrameDenyMiddleware.swift`, `Components/Flash.swift`, `Pages/ErrorPage.swift`
- Create: `Sources/App/Auth/OriginCheckMiddleware.swift`
- Create: `Public/css/app.css`, `Public/js/htmx.min.js` (aus WS kopiert), `Public/manifest.webmanifest`,
  `Public/favicon.svg`, `Public/img/icon-192.png`, `Public/img/icon-512.png`, `Public/apple-touch-icon.png`
- Test: `Tests/AppTests/LayoutTests.swift`, `ErrorPagesTests.swift`, `SecurityHeaderTests.swift`

**Interfaces:**
- Consumes: `AppConfig`, `Language` (Task 1)
- Produces:
  - `struct Texts: Sendable` – eine `let`-Eigenschaft pro Text, parametrisierte Texte als `@Sendable` Closures;
    `static let de: Texts`, `static let en: Texts`; `static func `for`(_ language: Language) -> Texts`;
    `let languageCode: String` (`"de"`/`"en"`); `func date(_ date: Date) -> String` (Locale `de_DE`/`en_US`,
    `.dateStyle = .medium`); `func number(_ value: Double, fractionDigits: Int) -> String`.
    Weil jede Instanz alle Eigenschaften setzen muss, prüft schon der Compiler die Vollständigkeit beider Sprachen.
    Jede spätere Task ergänzt ihre Texte in **beiden** Dateien.
  - `extension Request { var texts: Texts }`, `extension Application { var texts: Texts }`
  - `struct PageLayout<Content: HTML>: HTMLDocument { init(title: String, nav: NavContext?, texts: Texts, @HTMLBuilder content: () -> Content) }`
    – `<html lang=texts.languageCode>`, Titel `"\(title) · CookSwifty"`, `meta viewport "width=device-width, initial-scale=1, viewport-fit=cover"`,
    htmx-config wie WS (`responseHandling` mit Fehlerswap), `theme-color` je `prefers-color-scheme`, Manifest, Icons,
    CSS und htmx mit `AssetVersion`, `div#flash[aria-live=polite]`.
  - `struct NavContext { let displayName: String; let isAdmin: Bool; let active: NavItem }`,
    `enum NavItem { case recipes, newRecipe, account, admin }`
  - `struct HTMLResponse`, `extension Request { var isHTMX: Bool }`, `func flashError(_ message: String, status: HTTPStatus = .unprocessableEntity) -> HTMLResponse` (wie WS)
  - `struct OriginCheckMiddleware: AsyncMiddleware { init(allowedOrigin: String) }` – GET/HEAD frei; sonst muss
    `Origin` (normalisiert) gleich `allowedOrigin` sein; ohne `Origin` nur htmx-Requests; sonst 403 mit
    `texts.originRejected`.

Middleware-Reihenfolge in `configure`: `Middlewares()` neu, `FrameDenyMiddleware`, `HTMLErrorMiddleware`,
`FileMiddleware`, `AssetVersion.configure`, `OriginCheckMiddleware(allowedOrigin: config.publicOrigin)`, dann (Task 3)
Sessions.

CSS (`app.css`): Tokens nach WS `Public/css/app.css` (oklch), dazu helle Variante über
`@media (prefers-color-scheme: light)`; `color-scheme: light dark`; Grundschrift 16 px, `.recipe` 18 px; Inputs
`font-size: max(16px, 1rem)`; Buttons/Links in Leisten `min-height: 44px; min-width: 44px`;
`padding: env(safe-area-inset-*)` an Kopf und unterer Aktionsleiste; Raster `.recipe-grid` mit
`grid-template-columns: repeat(auto-fill, minmax(min(100%, 10rem), 1fr))` (2 Spalten bei 375 px);
`img { max-width: 100%; height: auto }`; `overflow-wrap: anywhere` für lange Wörter/URLs; Rezeptseite ab 48rem
zweispaltig (Zutaten | Schritte). Manifest: `name`/`short_name` „CookSwifty“, `display: standalone`, `start_url: /`.

- [ ] **Step 1: Failing tests**
  - `LayoutTests`: `germanLayoutHasLangAndViewport` (Seite rendern mit `Texts.de` → enthält `<html lang="de"`,
    `viewport-fit=cover`, `manifest.webmanifest`, `· CookSwifty</title>`), `englishLayoutUsesEnglish` (Config `en`,
    Fehlerseite enthält englischen Text und `lang="en"`), `manifestIsServed` (GET `/manifest.webmanifest` → 200,
    enthält `"display":"standalone"` bzw. `"standalone"`), `noHxBoost` (gerenderte Seite enthält kein `hx-boost`).
  - `ErrorPagesTests`: `notFoundIsHTMLInGerman` (GET `/nope` → 404, `text/html`, `texts.notFound`),
    `htmxErrorsGoToFlash` (htmx-Request auf unbekannten Pfad → `HX-Retarget: #flash`),
    `htmxSwapsErrorStatuses` (wie WS).
  - `SecurityHeaderTests`: `framesAreDenied` (`X-Frame-Options: DENY`, `frame-ancestors 'none'`),
    `postWithForeignOriginIsRejected` (POST `/logout` mit `Origin: https://evil.example` → 403),
    `postWithoutOriginOnlyForHTMX`.
- [ ] **Step 2:** `swift test` → FAIL.
- [ ] **Step 3:** Implementieren (Vorlagen WS `Web/Layout.swift`, `HTMLResponse.swift`, `HTMX.swift`,
  `AssetVersion.swift` mit `js/htmx.min.js` + `css/app.css`, `HTMLErrorMiddleware.swift` ohne API-Zweig,
  `FrameDenyMiddleware.swift`, `Components/Flash.swift`). Icons: schlichtes SVG (Kochtopf o. Ä.), PNGs daraus mit
  `sips`/`rsvg-convert` erzeugt.
- [ ] **Step 4:** `swift test` → PASS.
- [ ] **Step 5: Commit** `feat: add texts in German and English, layout, error pages and security headers`

### Task 3: Benutzer, Sessions, Anmelde-Regeln

**Files:**
- Create: `Sources/App/Auth/User.swift`, `WebSession.swift`, `AuthRedirectMiddleware.swift`,
  `RequireAdminMiddleware.swift`, `SessionLogin.swift`, `AccountService.swift`, `Migrations.swift`
- Test: `Tests/AppTests/AccountServiceTests.swift`, `SessionTests.swift`; Support: `Tests/AppTests/Support/Users.swift`

**Interfaces:**
- Consumes: `OIDCIdentity` (OIDCKit), `AppConfig.adminSubjects`
- Produces:
  - `final class User: Model, Authenticatable, SessionAuthenticatable` (`users`: `id` UUID, `oidc_issuer`,
    `oidc_subject` – zusammen unique –, `display_name`, `username` optional, `is_admin`, `created_at`,
    `last_login_at`)
  - `final class WebSession: Model` (`web_sessions`: `key_hash` unique, `user_id` optional mit Index, `data` JSON,
    `last_used_at`) und `struct HashedSessionDriver: AsyncSessionDriver` – wie WS `Auth/WebSession.swift`, plus:
    `user_id` wird bei `create`/`update` aus `data["_UserSession"]` gesetzt;
    `static func deleteAll(for userID: UUID, on db: any Database) async throws`.
    Cookie `cookswifty_session`, `isSecure = config.sessionCookieSecure`, HttpOnly, SameSite=Lax, 2 592 000 s.
  - `extension Request { func signInWithNewSession(_ user: User) async throws; var currentUser: User { get throws }; func nav(_ item: NavItem) throws -> NavContext }`
  - `struct AccountService { func signIn(_ identity: OIDCIdentity, now: Date) async throws -> User; static func displayName(for identity: OIDCIdentity) -> String }`
    und `extension Request { var accounts: AccountService }`; Lock `app.accountLock` (ein `actor` oder `NIOLock` um
    „suchen-oder-anlegen“).
  - Test-Helfer: `@discardableResult func createUser(_ app: Application, subject: String = "sub-1", name: String = "Anna", isAdmin: Bool = false) async throws -> User`

Regeln von `signIn` (Spec „Accounts und Zugang“): Suche über exakten `issuer` + `subject`. Neu: anlegen; Admin, wenn
`adminSubjects` leer und noch kein Account existiert, oder wenn `subject ∈ adminSubjects`. Bekannt: Anzeigename,
`username` (`preferredUsername`), `last_login_at` aktualisieren; `subject ∈ adminSubjects` → `is_admin = true`.
`displayName(for:)`: erstes nicht-leeres von `name`, `preferredUsername`, `email`, `subject`; Zeichen der Unicode-
Kategorien Cc/Cf entfernt, getrimmt, auf 80 Zeichen gekürzt.

- [ ] **Step 1: Failing tests** `AccountServiceTests`: `firstAccountBecomesAdmin`, `secondAccountIsNoAdmin`,
  `adminSubjectsDecideInsteadOfFirstLogin` (gesetzt `["boss"]` → erster Login „anna“ kein Admin, „boss“ Admin),
  `adminSubjectRegainsAdminOnLogin` (Admin entzogen, erneuter Login → wieder Admin),
  `knownAccountUpdatesNameAndLastLogin`, `sameSubjectOtherIssuerIsAnotherAccount`,
  `displayNameFallsBackAndIsCleaned` (`name: "A\u{0007}nna\u{200B}"` → `"Anna"`; nur `email` → E-Mail; 100 Zeichen → 80),
  `concurrentFirstLoginsMakeOneAdmin` (10 parallele `signIn` mit verschiedenen Subjects → genau ein Admin).
  `SessionTests`: `onlyHashOfCookieIsStored` (nach Login enthält `web_sessions.key_hash` nicht den Cookie-Wert),
  `sessionRowKnowsItsUser`, `idleSessionExpires` (`last_used_at` 31 Tage alt → Redirect auf `/login`),
  `deletedUserSessionRedirectsToLogin` (normal: 303 `/login`; htmx: `HX-Redirect: /login`).
  `withTestApp` registriert nach `configure` zwei Test-Routen: `GET /_test/me` (geschützt, liefert
  `currentUser.displayName`) und `GET /_test/login/:subject` (ruft `accounts.signIn` + `signInWithNewSession`);
  sie existieren nur in `AppTests`.
- [ ] **Step 2:** `swift test` → FAIL.
- [ ] **Step 3:** Implementieren (Vorlagen WS `Auth/WebSession.swift`, `SessionLogin.swift`, `AuthRedirectMiddleware.swift`,
  `RequireAdminMiddleware.swift`). `routes.swift`: `let protected = app.grouped(User.sessionAuthenticator(), AuthRedirectMiddleware())`.
  Aufräumen: `WebSession.deleteIdle(on:now:)` beim Start und dann alle 24 h (nur bei `serve`, wie WS-Hintergrundjobs).
- [ ] **Step 4:** `swift test` → PASS.
- [ ] **Step 5: Commit** `feat: add users, hashed sessions and sign-in rules`

### Task 4: OIDC-Login, Logout, `check-config`, Entwickler-Login

**Files:**
- Create: `Sources/App/Auth/AuthController.swift`, `Sources/App/Web/Pages/LoginPage.swift`,
  `Sources/App/Auth/CheckConfigCommand.swift`, `Sources/App/Auth/DevLoginController.swift`
- Test: `Tests/AppTests/LoginTests.swift`; Support: `Tests/AppTests/Support/LoginFlow.swift`

**Interfaces:**
- Consumes: Tasks 1–3; OIDCKit `OIDCFlowCookie<OIDCNoExtra>`, `OIDCUsedStates`, `PKCE`, `OIDCError`
- Produces:
  - Routen: `GET /login`, `GET /auth/start?returnTo=`, `GET /auth/callback`, `POST /logout`
  - `func isSafeReturnTo(_ path: String) -> Bool` – nur Pfade, die mit genau einem `/` beginnen, ohne `\`, ohne
    Steuerzeichen (Unicode-Skalare < 0x20 oder 0x7F), höchstens 2 000 Zeichen
  - Test-Helfer: `func login(_ app: Application, _ fake: FakeOIDCProvider, subject: String = "sub-1", name: String = "Anna") async throws -> HTTPHeaders`
    (läuft den echten Ablauf `/auth/start` → Callback mit `code=test-code&state=\(fake.lastState)`, gibt
    `HTTPHeaders.sameOrigin` + Session-Cookie zurück), `HTTPHeaders.sameOrigin` (`Origin`/`Host` localhost:8080),
    `.htmx`, `browserGet`/`browserPost` wie WS `Support/OIDCFlow.swift`.

Ablauf: `/login` zeigt einen Button „Mit {OIDC_NAME} anmelden“ (angemeldet → 303 `/`). `/auth/start`: kanonische
Adresse erzwingen wie WS `canonicalRedirect` (Marker `c=1`, gegen `PUBLIC_URL`), Flow-Cookie `cookswifty_oidc`
(Pfad `/auth`, `secure` = `sessionCookieSecure`), Redirect zur Authorization-URL. `/auth/callback`:
`error=access_denied` → Login-Seite 403 mit `texts.loginDenied`; anderes `error` → 400 `texts.loginFailed`;
Cookie fehlt/abgelaufen, `state` falsch oder schon benutzt → 400 `texts.loginExpired` mit Link „Erneut anmelden“;
`exchange`-Fehler: `.unreachable` → 503 `texts.providerUnreachable(name)`, `.misconfigured`/`.symmetricSigning` →
500 `texts.providerMisconfigured(name)`, sonst 400 `texts.loginFailed`; Grund (`logDescription`) ins Log (warning).
Erfolg: `accounts.signIn`, `signInWithNewSession`, Flow-Cookie löschen, 303 zu `returnTo` (wenn sicher) sonst `/`.
`POST /logout`: Session beenden, 303 `/login`.
`check-config`: lädt Config, ruft `provider.check()`, druckt `Issuer: … / Signing keys: N`, Fehler → `logDescription`
auf stderr, Exit 1.
**Entwickler-Login** (nur für lokale Vorschau): `GET /dev/login` wird **nur** registriert, wenn
`app.environment == .development` **und** `DEV_LOGIN_SUBJECT` gesetzt ist; meldet mit `OIDCIdentity(issuer: "dev", subject: <Wert>, name: "Dev")`
über `accounts.signIn` an. Warnung im Log beim Start.

- [ ] **Step 1: Failing tests** `LoginTests`: `loginPageShowsProviderButton` (enthält `Mit SSO anmelden`),
  `fullLoginCreatesAccountAndSession` (`login(...)` → GET `/_test/me` 200 `Anna`), `callbackWithWrongStateFails`
  (400, kein Account), `replayedCallbackFails` (zweiter identischer Callback → 400), `accessDeniedShowsMessage` (403),
  `unreachableProviderIs503`, `misconfiguredProviderIs500`, `returnToOnlyAcceptsLocalPaths`
  (`/recipes/x` → Redirect dorthin; `//evil.example`, `https://evil.example`, `/\evil`, `/a%0d%0aSet-Cookie:x` → `/`),
  `logoutEndsSession`, `startRedirectsToCanonicalAddress` (Host `127.0.0.1:8080` → 303 auf
  `http://localhost:8080/auth/start?…c=1`), `devLoginOnlyInDevelopment` (Testumgebung mit gesetztem
  `devLoginSubject` → `/dev/login` 404), `newSessionOnLogin` (Session-Cookie vor und nach Login verschieden).
- [ ] **Step 2:** `swift test` → FAIL.
- [ ] **Step 3:** Implementieren (Vorlage für Ablauf und Fehlerfälle: WS `Auth/OIDC/OIDCController.swift`, `start`/
  `callback`; ohne Link/Reauth/Einladung/Neues-Konto-Seite). `check-config` als `AsyncCommand`.
- [ ] **Step 4:** `swift test` → PASS.
- [ ] **Step 5: Commit** `feat: add OIDC-only sign-in, logout and check-config`

### Task 5: Rezepte und Bewertungen – Modelle und Services

**Files:**
- Create: `Sources/App/Recipes/Recipe.swift`, `RecipeRating.swift`, `RecipeText.swift`, `RecipeService.swift`,
  `RatingService.swift`, `RecipeMigrations.swift`
- Test: `Tests/AppTests/RecipeTextTests.swift`, `RecipeServiceTests.swift`, `RatingServiceTests.swift`;
  Support: `Tests/AppTests/Support/Seed.swift`

**Interfaces:**
- Consumes: `User` (Task 3), `Texts` (Fehlermeldungen)
- Produces:
  - `struct RecipeItem: Codable, Sendable, Equatable { var text: String; var isHeading: Bool }`
  - `final class Recipe: Model` (`recipes`: Felder der Spec; `ingredients`/`instructions` als JSON `[RecipeItem]`;
    zusätzlich `search_text` = kleingeschriebener Titel + Zutaten-Texte, `title_key` = `title.lowercased()` für die
    Sortierung; `created_by` optionaler Parent `User` mit `ON DELETE SET NULL`)
  - `final class RecipeRating: Model` (`recipe_ratings`, unique `recipe_id`+`user_id`, beide `ON DELETE CASCADE`)
  - `enum RecipeText { static func ingredients(from text: String) -> [RecipeItem]; static func instructions(from text: String) -> [RecipeItem]; static func text(ingredients: [RecipeItem]) -> String; static func text(instructions: [RecipeItem]) -> String }`
    – Zutaten: jede nicht-leere Zeile ein Eintrag; Zeile mit führendem `#` (beliebig viele, danach getrimmt) ist
    Überschrift. Schritte: Blöcke durch Leerzeilen getrennt; eine `#`-Zeile ist eine eigene Überschrift (auch mitten
    im Block); übrige Zeilen eines Blocks bilden mit `\n` verbunden einen Schritt. `\r\n` wird wie `\n` behandelt.
  - `struct RecipeInput: Sendable { title, description?, servings?, prepMinutes?, cookMinutes?, totalMinutes?, sourceURL?: String…, ingredients: [RecipeItem], instructions: [RecipeItem] }`
  - `enum RecipeSort: String, CaseIterable, Sendable { case newest, title, rating }`
  - `struct RecipeSummary: Sendable { id: UUID; title: String; imageFile: String?; averageStars: Double?; ratingCount: Int; createdAt: Date }`
  - `struct RecipeService` mit `create(_ input: RecipeInput, by user: User, imageFile: String?) async throws -> Recipe`,
    `update(_ id: UUID, with input: RecipeInput) async throws -> Recipe`, `find(_ id: UUID) async throws -> Recipe` (404),
    `delete(_ id: UUID, by user: User) async throws -> String?` (403 außer Ersteller/Admin; gibt den Namen der
    Bilddatei zurück, die der Aufrufer danach über `ImageStore.delete` entfernt), `list(query: String?, sort: RecipeSort) async throws -> [RecipeSummary]`,
    `randomID(query: String?, excluding: UUID?) async throws -> UUID?`, `static func validate(_ input: RecipeInput, texts: Texts) throws -> RecipeInput`
    (trimmt, leere Strings → `nil`, Grenzen aus Global Constraints; Fehler `Abort(.unprocessableEntity, reason: texts.…)`)
  - `struct RatingService` mit `set(recipeID: UUID, user: User, stars: Int?, comment: String?) async throws`
    (Sterne nur 1–5, sonst 422; Kommentar getrimmt, leer → `nil`, ≤ 5 000; beide `nil` → Zeile löschen),
    `ratings(for recipeID: UUID) async throws -> [RatingView]` (`RatingView { userID, displayName, stars?, comment?, updatedAt }`,
    neueste zuerst)
  - `extension Request { var recipes: RecipeService; var ratings: RatingService }`
  - Seed: `@discardableResult func seedRecipe(_ app: Application, title: String, ingredients: [String] = [], by user: User, createdAt: Date = .now) async throws -> Recipe`

Suche: Suchbegriff getrimmt und kleingeschrieben (`lowercased()` in Swift, damit Umlaute passen), `%`/`_`/`\` mit
`\` escaped, `search_text LIKE ? ESCAPE '\'`. Sortierung: `newest` = `created_at` absteigend; `title` = `title_key`
aufsteigend; `rating` = Durchschnitt absteigend, ohne Bewertung ans Ende, bei Gleichstand Titel. Durchschnitt und
Anzahl per SQL-Aggregat über `recipe_ratings` (nur `stars IS NOT NULL`), Sortierung danach in Swift.
`randomID`: Kandidaten wie `list` (ohne Sortierung); `excluding` wird entfernt, solange mehr als ein Kandidat bleibt.

- [ ] **Step 1: Failing tests**
  - `RecipeTextTests`: `ingredientLinesAndHeadings` (`"# Teig\n200 g Mehl\n\n1 Ei"` → Überschrift „Teig“, „200 g Mehl“,
    „1 Ei“), `instructionBlocksAndHeadings` (`"Ofen vorheizen.\n\n# Füllung\nÄpfel schälen\nund schneiden."` → Schritt,
    Überschrift, Schritt `"Äpfel schälen\nund schneiden."`), `windowsLineEndings`, `roundTrip` (text → items → text
    stabil).
  - `RecipeServiceTests`: `createAndFind`, `validationTrimsAndLimits` (Titel leer → 422; 201 Zeichen → 422;
    Quelle `ftp://x` → 422; Minuten 10 081 → 422), `searchMatchesTitleAndIngredients`,
    `searchIgnoresCaseIncludingUmlauts`, `searchEscapesWildcards` (`"%"` findet nur Rezepte mit `%`),
    `sortNewestTitleRating` (drei Rezepte, Bewertungen 5/3/keine → `rating` liefert 5, 3, ohne),
    `randomRespectsQueryAndExclusion` (100 Ziehungen mit Suche „kuchen“ → nur Kuchen-IDs; `excluding` nie gezogen,
    außer es ist der einzige Treffer), `randomWithoutRecipesIsNil`, `deleteOnlyByCreatorOrAdmin` (anderer User → 403),
    `deleteRemovesRatings`, `deletingUserKeepsRecipesWithoutCreator`.
  - `RatingServiceTests`: `setStarsAndComment`, `starsOutOfRangeRejected` (0, 6 → 422), `emptyRatingDeletesRow`,
    `oneRatingPerUserAndRecipe` (zweites `set` überschreibt), `averageCountsOnlyStars` (Kommentar ohne Sterne zählt
    nicht in Durchschnitt/Anzahl).
- [ ] **Step 2:** `swift test` → FAIL.
- [ ] **Step 3:** Implementieren; Migrationen in `configure` anhängen.
- [ ] **Step 4:** `swift test` → PASS.
- [ ] **Step 5: Commit** `feat: add recipes and per-person ratings with search, sorting and random pick`

### Task 6: Bilder

**Files:**
- Create: `Sources/App/Recipes/ImageStore.swift`, `Sources/App/Recipes/ImageController.swift`
- Modify: `configure.swift` (Store anlegen)
- Test: `Tests/AppTests/ImageTests.swift`

**Interfaces:**
- Produces:
  - `struct ImageStore: Sendable { init(directory: URL); func save(_ data: Data) throws -> String; func delete(_ name: String); func url(_ name: String) -> URL?; static func kind(of data: Data) -> ImageKind?; static func isValidName(_ name: String) -> Bool }`
    – `enum ImageKind { case jpeg, png, webp }` (Endungen `jpg`/`png`/`webp`; JPEG `FF D8 FF`, PNG
    `89 50 4E 47 0D 0A 1A 0A`, WebP `RIFF` + 4 Bytes + `WEBP`); `save` wirft 422 (`texts.imageInvalid`) bei
    unbekanntem Typ und 413 (`texts.imageTooLarge`) über 10 485 760 Bytes; Name `<UUID kleingeschrieben>.<ext>`,
    atomar geschrieben; `isValidName` = Regex `^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(jpg|png|webp)$`
  - `extension Application { var images: ImageStore }` (Ordner `<dataDirectory>/images`, beim Start angelegt)
  - Route `GET /images/:name` (geschützt): ungültiger oder fehlender Name → 404; Antwort mit passendem
    `Content-Type`, `Cache-Control: private, max-age=31536000, immutable`, `X-Content-Type-Options: nosniff`.

- [ ] **Step 1: Failing tests** `ImageTests`: `detectsKindsByMagicBytes`, `disguisedHTMLRejected` (Daten
  `<html>…` → `save` wirft 422, Ordner leer), `tooLargeRejected` (10 485 761 Bytes JPEG-Header → 413),
  `servedOnlyWhenLoggedIn` (ohne Login → 303 `/login`), `servedWithCacheHeaders`, `pathTricksAre404`
  (`/images/..%2Fcookswifty.sqlite`, `/images/abc.jpg`, `/images/<uuid>.svg` → 404), `deleteRemovesFile`.
- [ ] **Step 2:** `swift test` → FAIL.
- [ ] **Step 3:** Implementieren.
- [ ] **Step 4:** `swift test` → PASS.
- [ ] **Step 5: Commit** `feat: store recipe images on the data volume`

### Task 7: Startseite, Suche, Zufall

**Files:**
- Create: `Sources/App/Recipes/RecipesController.swift`, `Sources/App/Web/Pages/RecipesPage.swift`,
  `Sources/App/Web/Components/RecipeGrid.swift`, `Sources/App/Web/Components/SiteNav.swift`, `Components/Stars.swift`
- Test: `Tests/AppTests/RecipesPageTests.swift`

**Interfaces:**
- Consumes: `RecipeService.list`, `randomID` (Task 5), `PageLayout`, `NavContext` (Task 2)
- Produces:
  - Routen (geschützt): `GET /` (Parameter `q`, `sort`), `GET /random?q=&not=`
  - `struct RecipeGrid: HTML { init(recipes: [RecipeSummary], query: String?, texts: Texts) }` mit `id="recipe-grid"`
  - `struct Stars: HTML { init(average: Double?, count: Int, texts: Texts) }` (z. B. „★ 4,3 (3)“, deutsch mit Komma;
    ohne Bewertung „–“; `aria-label` = `texts.starsLabel(average, count)`)
  - `SiteNav` (Marke „CookSwifty“, Rezepte, + Rezept, Konto, Admin nur für Admins, Abmelden als `POST /logout`;
    Handy: CSS-Burger wie WS, ohne `hx-boost`)

Startseite: Suchfeld (`type=search`, `name=q`, `hx-get="/"`, `hx-trigger="input changed delay:300ms, search"`,
`hx-target="#recipe-grid"`, `hx-select="#recipe-grid"`, `hx-swap="outerHTML"`, `hx-push-url="true"`), Sortier-Select
(gleiches Ziel, `hx-include` des Suchfelds), Button 🎲 `texts.random` als Link `/random?q=<q>` (fehlt, wenn die Sammlung
leer ist), `+ Rezept` → `/recipes/new`. htmx-Anfragen bekommen nur das Raster. Leere Sammlung: Hinweis
`texts.emptyCollection` mit Link zum Anlegen; keine Treffer: `texts.noResults(query)`.
`/random`: 303 zu `/recipes/<id>`; keine Kandidaten → 303 zu `/` (mit `q`).

- [ ] **Step 1: Failing tests** `RecipesPageTests`: `listShowsCardsWithStars`, `searchFragmentForHTMX`
  (htmx-Request mit `q=kuchen` → Antwort beginnt mit `id="recipe-grid"`-Element, kein `<html`),
  `emptyCollectionHidesRandom`, `noResultsMessage`, `randomRedirectsToMatchingRecipe`,
  `randomWithNotSkipsCurrent`, `randomWithoutMatchesGoesHome`, `adminLinkOnlyForAdmins`, `pageEscapesTitles`
  (Titel `<script>` erscheint escaped), `englishTexts` (Config `en` → „Random“, „New recipe“).
- [ ] **Step 2:** `swift test` → FAIL.
- [ ] **Step 3:** Implementieren.
- [ ] **Step 4:** `swift test` → PASS.
- [ ] **Step 5: Commit** `feat: add the recipe list with search, sorting and random recipe`

### Task 8: Rezeptseite, Bewertungen, Bildschirm wach halten

**Files:**
- Create: `Sources/App/Web/Pages/RecipePage.swift`, `Sources/App/Web/Components/RatingsBlock.swift`,
  `Public/js/wakelock.js`
- Modify: `RecipesController.swift` (Routen)
- Test: `Tests/AppTests/RecipePageTests.swift`

**Interfaces:**
- Consumes: `RecipeService.find`, `RatingService` (Task 5), `ImageStore` (Task 6)
- Produces:
  - Routen: `GET /recipes/:id`, `POST /recipes/:id/rating` (Formular `stars` = `""` oder `1`…`5`, `comment`;
    htmx → Antwort ist `RatingsBlock`), `POST /recipes/:id/delete` (303 `/`; htmx → `HX-Redirect: /`)
  - `struct RatingsBlock: HTML { init(recipeID: UUID, mine: RatingView?, others: [RatingView], texts: Texts) }` mit
    `id="ratings"`, Formular `hx-post`, `hx-target="#ratings"`, `hx-swap="outerHTML"`; Sterne als 5 Radio-Buttons
    plus „keine“, Tap-Flächen ≥ 44 px

Rezeptseite: Bild (oder nichts), Titel, Beschreibung (Zeilenumbrüche erhalten), Portionen, Zeiten
(`texts.minutes(n)`), Quelle (`target=_blank`, `rel="noopener noreferrer"`, Host als Linktext), Zutaten als `ul`
(Überschriften als `h3`, Liste danach neu begonnen), Schritte als `ol` je Abschnitt mit fortlaufender Nummer
(`start`), Schalter `label#wake-lock[hidden]` mit Checkbox `texts.keepScreenOn`, Skript `/js/wakelock.js`
(`AssetVersion`), Aktionen Bearbeiten, „Noch eins“ (`/random?not=<id>`, nur wenn es mehr als ein Rezept gibt),
Löschen (nur Ersteller/Admin; `hx-confirm` = `texts.confirmDelete(title)`; nach `recipes.delete` die zurückgegebene
Bilddatei mit `images.delete` entfernen), Bewertungsblock. Auf schmalen Bildschirmen stehen Bearbeiten, „Noch eins“
und der Wach-Schalter in einer unten fixierten Leiste (`position: sticky; bottom: 0`, Safe-Area-Abstand), damit sie
ohne Zurückscrollen erreichbar sind.
`wakelock.js` (< 40 Zeilen): wenn `'wakeLock' in navigator && window.isSecureContext`: `hidden` entfernen; Zustand in
`localStorage["cookswifty.wakeLock"]` (`"on"`/fehlend); an → `navigator.wakeLock.request("screen")`, bei
`visibilitychange` → sichtbar erneut anfordern; aus → `release()`. Fehler beim Anfordern: Checkbox zurücksetzen.

- [ ] **Step 1: Failing tests** `RecipePageTests`: `showsIngredientsHeadingsAndNumberedSteps` (zweiter Abschnitt
  `<ol start="3"`), `sourceLinkIsSafe`, `wakeLockToggleHiddenByDefaultWithScript` (enthält `id="wake-lock"` mit
  `hidden` und `/js/wakelock.js`), `ownRatingEditableOthersListed`, `ratingPostReturnsBlockForHTMX`,
  `ratingWithInvalidStarsIs422`, `deleteButtonOnlyForCreatorOrAdmin`, `deleteRedirectsHome`,
  `deleteByOtherUserIs403`, `unknownRecipeIs404`, `anotherOneOnlyWithMoreThanOneRecipe`.
- [ ] **Step 2:** `swift test` → FAIL.
- [ ] **Step 3:** Implementieren.
- [ ] **Step 4:** `swift test` → PASS.
- [ ] **Step 5: Commit** `feat: add the recipe page with ratings and keep-screen-on`

### Task 9: Anlegen und Bearbeiten

**Files:**
- Create: `Sources/App/Web/Pages/RecipeFormPage.swift`
- Modify: `RecipesController.swift`
- Test: `Tests/AppTests/RecipeFormTests.swift`

**Interfaces:**
- Consumes: `RecipeText`, `RecipeService.create/update/validate`, `ImageStore.save/delete`
- Produces:
  - Routen: `GET /recipes/new`, `POST /recipes` (multipart, Body bis 12 MB), `GET /recipes/:id/edit`,
    `POST /recipes/:id` (multipart)
  - `struct RecipeForm: Content` (Felder `title`, `description`, `servings`, `prepMinutes`, `cookMinutes`,
    `totalMinutes`, `sourceURL`, `ingredients`, `instructions`, `image: File?`, `removeImage: Bool?`) und
    `func input() -> RecipeInput` (über `RecipeText`)
  - `struct RecipeFormPage: HTML { init(form: RecipeForm?, recipe: Recipe?, errors: [String], texts: Texts, nav: NavContext) }`
    – Plan 3 erweitert diese Seite um „Von URL“ und „Datei importieren“.

Formular: normaler (nicht-htmx) `multipart/form-data`-POST; Titel `required`; Minutenfelder `inputmode="numeric"`;
Quelle `type="url"`; Bild `type="file"` mit `accept="image/jpeg,image/png,image/webp"`; beim Bearbeiten Vorschau des
Bildes und Checkbox „Bild entfernen“. Hinweis unter den Textfeldern: `texts.headingHint` („Zeilen mit # werden
Überschriften“) und `texts.stepsHint` („Schritte durch eine Leerzeile trennen“). Fehler: Seite mit Eingaben und
Fehlerliste, Status 422; ein schon gespeichertes neues Bild wird dann wieder gelöscht. Erfolg: 303 `/recipes/<id>`.
Bild ersetzen/entfernen löscht die alte Datei erst nach erfolgreichem Speichern.

- [ ] **Step 1: Failing tests** `RecipeFormTests`: `newFormRendersEmpty`, `createWithImage` (multipart mit
  JPEG-Bytes → 303, Rezept hat Bild, Datei existiert), `createWithoutImage`, `invalidInputShowsErrorsAndKeepsValues`
  (Titel leer → 422, Zutaten-Text bleibt im Formular), `invalidImageShowsError` (HTML als Bild → 422, keine Datei),
  `editFormShowsTextWithHeadings` (Zutaten mit Überschrift → Textfeld enthält `# Teig`), `updateReplacesImageAndDeletesOld`,
  `removeImage`, `postWithoutOriginRejected` (403).
- [ ] **Step 2:** `swift test` → FAIL.
- [ ] **Step 3:** Implementieren.
- [ ] **Step 4:** `swift test` → PASS.
- [ ] **Step 5: Commit** `feat: create and edit recipes with an image`

### Task 10: Konto und Admin → Benutzer

**Files:**
- Create: `Sources/App/Account/AccountController.swift`, `Sources/App/Web/Pages/AccountPage.swift`,
  `Sources/App/Admin/AdminUsersController.swift`, `Sources/App/Admin/AdminUsersService.swift`,
  `Sources/App/Web/Pages/AdminUsersPage.swift`
- Test: `Tests/AppTests/AccountPageTests.swift`, `AdminUsersTests.swift`

**Interfaces:**
- Consumes: `User`, `WebSession.deleteAll(for:on:)` (Task 3), `AppConfig.adminSubjects`
- Produces:
  - `GET /account` (Anzeigename, `sub` und Issuer in `<code>` zum Kopieren, Abmelden)
  - `struct AdminUsersService { func list() async throws -> [User]; func setAdmin(_ id: UUID, _ value: Bool, by actor: User) async throws; func forceLogout(_ id: UUID) async throws; func delete(_ id: UUID, by actor: User) async throws }`
    – Regeln: nicht sich selbst (Admin nehmen/löschen → 409 `texts.notYourself`); letzter Admin nicht entziehbar/löschbar
    (409 `texts.lastAdmin`); Subjects aus `ADMIN_SUBJECTS` nicht entziehbar (409 `texts.adminBySubject`);
    `delete` beendet Sessions, löscht Bewertungen (Cascade), Rezepte behalten (Ersteller `NULL`).
  - Routen (Admin): `GET /admin/users`, `POST /admin/users/:id/admin` (`value=true|false`),
    `POST /admin/users/:id/logout`, `POST /admin/users/:id/delete` (htmx; Antwort: aktualisierte Liste, Fehler in `#flash`)

- [ ] **Step 1: Failing tests** `AccountPageTests`: `showsNameAndSubject`. `AdminUsersTests`: `nonAdminGets403`,
  `listShowsUsersWithLastLogin`, `makeAndRevokeAdmin`, `cannotRevokeSelf`, `lastAdminProtected`,
  `adminSubjectProtected`, `forceLogoutEndsSessions` (Session des Users danach → Redirect `/login`),
  `deleteUserKeepsRecipesRemovesRatings`, `deletedUserGetsNewEmptyAccountOnNextLogin`.
- [ ] **Step 2:** `swift test` → FAIL.
- [ ] **Step 3:** Implementieren.
- [ ] **Step 4:** `swift test` → PASS.
- [ ] **Step 5: Commit** `feat: add the account page and user administration`

### Task 11: Docker, CI, Releases, Doku

**Files:**
- Create: `Dockerfile`, `scripts/docker-entrypoint.sh`, `scripts/next-version.sh`, `scripts/release-notes.sh`,
  `docker-compose.yml`, `.github/workflows/docker.yml`, `.github/workflows/image-check.yml`
- Create: `README.md`, `docs/installation.md`, `docs/configuration.md`, `docs/sso.md`, `docs/operations.md`,
  `docs/releases.md`, `docs/development.md`
- Modify: `CHANGELOG.md` (`## [0.1.0] – <Datum>`, `### Added`)
- Test: `Tests/AppTests/ReleaseScriptTests.swift`

**Interfaces:**
- Consumes: alles

Übernahmen aus WS mit Namen `cookswifty`: `Dockerfile` (Build `swift:6.4-noble`, Laufzeit `ubuntu:noble`, User
`vapor`, `cp -RL Public`, `ENV DATABASE_PATH=/data/cookswifty.sqlite`, `VOLUME /data`, `EXPOSE 8080`, ENTRYPOINT/CMD wie
WS), `scripts/docker-entrypoint.sh`, `scripts/next-version.sh`, `scripts/release-notes.sh`, Workflows (Image
`ghcr.io/<owner>/cookswifty`, Release-Titel `CookSwifty <version>`), `ReleaseScriptTests` (alle fünf Tests).
`docker-compose.yml`: Volume `cookswifty-data`, Pflichtvariablen mit `:?` (`PUBLIC_URL`, `OIDC_ISSUER`,
`OIDC_CLIENT_ID`, `OIDC_CLIENT_SECRET`, `TOKEN_KEY`). Docs (Englisch, UI-Begriffe deutsch mit Übersetzung):
installation (Compose, Reverse-Proxy mit `client_max_body_size 200m`, HTTPS-Hinweis für „Bildschirm anlassen“),
configuration (Tabelle aller Variablen aus Task 1), sso (Callback `<PUBLIC_URL>/auth/callback`, Gruppen-Einschränkung
beim Provider für Pocket ID, Authentik, Keycloak; Hinweis „ohne Einschränkung kommt jeder mit Provider-Konto
herein“; erster Account Admin; `ADMIN_SUBJECTS`; Entzug und „Abmelden erzwingen“; `check-config`), operations
(Sicherung = Volume, Logs, `/healthz`), releases (Abschnitte wie WS: Compatibility, Image tags, How releases are
built, Testing a beta), development (lokaler Start mit `DEV_LOGIN_SUBJECT`, Tests).

- [ ] **Step 1: Failing tests** `ReleaseScriptTests` aus WS übernehmen → FAIL (Skripte fehlen).
- [ ] **Step 2:** Skripte kopieren → `swift test --filter ReleaseScriptTests` PASS.
- [ ] **Step 3:** Dockerfile, Entrypoint, Compose, Workflows, Doku, CHANGELOG.
- [ ] **Step 4:** `docker build -t cookswifty .` → Erfolg; `docker run --rm -e PUBLIC_URL=http://localhost:8080 -e OIDC_ISSUER=https://id.example.test -e OIDC_CLIENT_ID=x -e OIDC_CLIENT_SECRET=y -e TOKEN_KEY=$(openssl rand -base64 32) cookswifty check-config`
  → Exit 1 mit `Provider unreachable` (kein Provider erreichbar) statt Absturz. Ist Docker lokal nicht verfügbar:
  Schritt im Ledger als nicht ausgeführt vermerken; der `image-check`-Workflow übernimmt.
- [ ] **Step 5:** `swift test` → PASS (ganze Suite).
- [ ] **Step 6: Commit** `build: add Docker image, CI and release workflow; docs: describe installation and SSO`

### Task 12: Prüfung im Browser und Veröffentlichung

**Files:**
- Create: `.claude/launch.json` (Vorschau-Server `cookswifty`: `swift run App serve --env development`, Port 8080,
  Umgebung `DATABASE_PATH=.dev/dev.sqlite`, `DATA_DIR=.dev`, `PUBLIC_URL=http://localhost:8080`,
  `OIDC_ISSUER=https://id.example.test`, `OIDC_CLIENT_ID=dev`, `OIDC_CLIENT_SECRET=dev`, `DEV_LOGIN_SUBJECT=dev`)
- Modify: `.gitignore` (`.dev/`)

- [ ] **Step 1:** Vorschau starten, `/dev/login` öffnen, drei Rezepte anlegen (eins mit Bild, eins mit Überschriften
  in Zutaten und Schritten), eines bewerten.
- [ ] **Step 2:** Bei 375 × 812 und 768 × 1024, je hell und dunkel, prüfen: Startseite, Rezeptseite, Formular,
  Konto, Admin. Erwartet: kein horizontales Scrollen (`document.documentElement.scrollWidth <= innerWidth`), Tap-
  Flächen ≥ 44 px (`getBoundingClientRect` der Buttons/Links in Leisten), Eingabe-Schrift ≥ 16 px
  (`getComputedStyle`), Raster zweispaltig bei 375 px. Funde beheben (mit Test, wo serverseitig prüfbar), Screenshots
  dem Nutzer zeigen.
- [ ] **Step 3:** „Bildschirm anlassen“: Schalter sichtbar (localhost ist sicherer Kontext), an → nach Neuladen
  weiter an (`localStorage`), `navigator.wakeLock`-Anforderung ohne Konsolenfehler.
- [ ] **Step 4:** Englisch: mit `APP_LANGUAGE=en` neu starten, Stichprobe aller Seiten ohne deutschen Text.
- [ ] **Step 5: Commit** `chore: add the local preview configuration` (und Fixes aus Step 2–4 je eigener Commit).
- [ ] **Step 6: Nutzer fragen**, ob `PaddXy95/cookswifty` (öffentlich) angelegt, `dev` gepusht und – was ein Image
  `0.1.0` und ein GitHub-Release erzeugt – `dev` nach `main` gemergt und gepusht werden soll. Erst nach Ja:
  `gh repo create PaddXy95/cookswifty --public --source . --remote origin`, `git push -u origin dev`,
  `git switch main && git merge --no-ff dev && git push -u origin main`, CI beobachten (`gh run watch`), Release und
  Image prüfen (`gh release view v0.1.0`).
