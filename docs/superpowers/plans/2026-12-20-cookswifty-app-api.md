# CookSwifty – App-API Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Eine stabile, versionierte JSON-API (`/api/v1`) für eine spätere iOS-App, mit Geräte-Anmeldung über den
Browser (PKCE) und einem generierten Swift-Client `CookSwiftyClient`, die nur die Services nutzt, die auch das Web nutzt.

**Architecture:** Wie WatchSwifty: `Sources/CookSwiftyAPI/openapi.yaml` ist die einzige Quelle; swift-openapi-generator
erzeugt zur Build-Zeit Typen + Server-Protokoll (Target `CookSwiftyAPI`, `package`) und Typen + Client (Library
`CookSwiftyClient`, `public`, wachsende Enums offen). `APIHandler` im Target `App` implementiert `APIProtocol` in
Dateien pro Gruppe und ruft ausschließlich die bestehenden Services. Anmeldung: `/api/authorize` im System-Browser →
normaler OIDC-Login → „Gerät verbinden“ → Einmal-Code → `POST /v1/auth/token` → Geräte-Token `cs_…` (nur Hash
gespeichert). Die API akzeptiert nur `Authorization: Bearer`, keine Session-Cookies.

**Tech Stack:** wie bisher; neu: `swift-openapi-generator` (from 1.14.4), `swift-openapi-runtime` (from 1.13.4),
`swift-openapi-vapor` (from 1.2.0) – dieselben Versionen wie WatchSwifty.

**Spec:** `docs/superpowers/specs/2026-12-20-recipe-app-design.md`, Abschnitte „App-API (`/api/v1`)“, „Datenmodell“
(`api_tokens`), „Accounts und Zugang“, „Rechte“, „Bilder“ und „Nachträge“. Plan 4 von 4. Vorbild im Code:
`../watchswifty/Sources/App/API/*` und `../watchswifty/Sources/WatchSwiftyClient/OpenValues.swift`.

## Global Constraints

- Arbeit auf Branch `feature/app-api` von `dev`; Merge nach `dev` erst nach Bestätigung durch den Nutzer.
- **Spec zuerst:** jede Operation erst in `openapi.yaml`, dann im Handler. `Public/api/openapi.yaml` und
  `Sources/CookSwiftyClient/openapi.yaml` sind Symlinks auf `Sources/CookSwiftyAPI/openapi.yaml` (Dockerfile kopiert
  `Public` schon mit `cp -RL`).
- **Fehler:** immer `{"code": String, "message": String}`. `code` stabil, englisch, snake_case; `message` aus `Texts`
  (`APP_LANGUAGE`). Codes: `unauthorized` 401, `forbidden` 403, `not_found` 404, `invalid_input` 400/422, `conflict`
  409, `too_large` 413, `too_many_requests` 429, `unavailable` 503, `internal` 500, dazu beim URL-Import
  `address_invalid`, `address_not_allowed`, `page_unreachable`, `page_too_large`, `no_recipe_found` (alle 422).
- **Anmeldung:** nur `Bearer cs_…`; Token = `cs_` + 32 Zufallsbytes base64url; gespeichert nur SHA-256; gültig 90 Tage
  ab letzter Nutzung (Spec); „Abmelden erzwingen“ und Account löschen beenden auch alle Geräte-Tokens.
  Rücksprung-Adresse fest: `dev.patmei.cookswifty:/auth`. Einmal-Code 60 s gültig, einmal einlösbar, PKCE S256.
- **CSRF:** `OriginCheckMiddleware` lässt Pfade unter `/api/v1/` durch (Bearer, keine Cookies); `/api/authorize`
  (Web-Formular) bleibt geprüft.
- **Grenzen:** JSON-Body ≤ 1 MB, Bild ≤ 10 MB (Body ≤ 12 MB), Import-Datei ≤ 200 MB mit derselben `ImportUploadLimit`
  wie im Web; Seiten `limit` 1–100 (Standard 50).
- **Gemeinsame Services:** Handler rufen nur `RecipeService`, `RatingService`, `CommentService`, `ImageStore`,
  `ImportService`/`ImportJobs`, `AdminUsersService`, `APITokenService`; neue Regeln gehören in den Service, nicht in den
  Handler. Keine Logik doppelt.
- **Offene Werte im Client:** `ImportJobStatus` und `ImportNoteKind` per `typeOverrides` als offene Typen
  (`OpenValues.swift`), Liste `known` getestet.
- Alle sichtbaren Texte (Zustimmungsseite, Geräte auf der Konto-Seite, Fehler-`message`) de **und** en; Logs Englisch.

## Review Focus

1. **Session-Cookie öffnet die API nicht:** Anfrage an `/api/v1/me` nur mit `cookswifty_session` → 401 → Test in Task 2.
2. **Origin-Ausnahme nur für `/api/v1/`:** `POST /api/authorize` ohne `Origin` → 403 → Test in Task 2.
3. **Code-Missbrauch:** falscher Verifier, zweite Einlösung, abgelaufener Code, fremde `redirect_uri` → 400 und kein
   Token → Tests in Task 2.
4. **Entzug wirkt sofort:** gelöschter Account, „Abmelden erzwingen“, abgemeldetes Gerät → nächste Anfrage 401 →
   Tests in Task 2 und 6.
5. **Manipulierte Seiten-Angaben und fremde Objekte:** `cursor=abc`, `limit=0`/`1000` → 400; fremder Import-Job,
   fremder Kommentar löschen, Rezept löschen ohne Recht, Admin-Endpunkt als Nicht-Admin → 404/403 → Tests in Task 3–6.

---

### Task 1: Grundgerüst der API

**Files:**
- Modify: `Package.swift` (Abhängigkeiten, Targets `CookSwiftyAPI` und `CookSwiftyClient`, Produkt `CookSwiftyClient`),
  `Sources/App/configure.swift` (`try registerAPI(app)`), `Sources/App/Auth/OriginCheckMiddleware.swift`
- Create: `Sources/CookSwiftyAPI/{openapi.yaml, openapi-generator-config.yaml, CookSwiftyAPI.swift}`,
  `Sources/CookSwiftyClient/{openapi.yaml → symlink, openapi-generator-config.yaml, CookSwiftyClient.swift}`,
  `Public/api/openapi.yaml → symlink`, `Sources/App/API/{APIRoutes, APIHandler, APIHandler+Meta, APIContext,
  APIContextMiddleware, APIError, APIErrorMiddleware, BodyLimitMiddleware, EmptyBodyMiddleware}.swift`,
  `Sources/App/Web/Pages/APIDocsPage.swift`
- Test: `Tests/AppTests/APIBasicsTests.swift`

**Interfaces:**
- Produces: `registerAPI(_ app: Application) throws` (mountet unter `/api`, Spec-Pfade beginnen mit `/v1/`);
  `struct APIHandler: APIProtocol`; `enum APIContext { @TaskLocal static var current: (request: Request, user: User?)?;
  static func requireUser() throws -> User; static func requireAdmin() throws -> User }`;
  `struct APIError: Error { let status: HTTPStatus; let code: String; let message: String }` mit
  `static func from(_ error: any Error, texts: Texts) -> APIError` (Abort 4xx → passender Code, `reason` als `message`);
  `GET /v1/version` → `{ "server": AppVersion.current.label, "api": "1" }` ohne Anmeldung;
  `GET /api` → `APIDocsPage` (kurz: wofür, Link auf `/api/openapi.yaml` und `docs/app-api.md`, keine fremden Skripte).

- [ ] **Step 1: Failing tests** `APIBasicsTests`: `versionWithoutLogin` (200, `api == "1"`), `unknownPathIsJSONError`
  (`/api/v1/nope` → 404, Body `{"code":"not_found",…}`), `specIsServed` (`/api/openapi.yaml` enthält `openapi: 3.1`),
  `docsPageRenders` (`/api` → 200, Link auf die Spec), `apiPostSkipsOriginCheck` (POST unter `/api/v1/` ohne Origin
  bekommt nicht 403 vom Origin-Check), `webPostStillChecked` (`POST /recipes` ohne Origin → 403).
- [ ] **Step 2–4:** FAIL → implementieren (Struktur aus WatchSwifty übernehmen, Namen anpassen) → PASS.
- [ ] **Step 5: Commit** `feat(api): add the API skeleton with version, errors and docs page`

### Task 2: Geräte-Anmeldung und Geräte

**Files:**
- Create: `Sources/App/API/{APIToken, APITokenService, AuthCodeStore, PKCE, APIAuthorizeController,
  APIHandler+Auth, APIHandler+Account}.swift`, `Sources/App/Web/Pages/AuthorizePage.swift`
- Modify: `configure.swift` (Migration `CreateAPITokens` ans Ende; abgelaufene Tokens in der täglichen Aufräumarbeit),
  `Sources/App/Account/AccountController.swift` + Konto-Seite (Liste „Verbundene Geräte“ mit „Abmelden“),
  `Sources/App/Admin/AdminUsersService.swift` (`forceLogout` und `delete` löschen auch Tokens), `Texts*.swift`,
  `openapi.yaml`
- Test: `Tests/AppTests/APIAuthTests.swift`, `Tests/AppTests/AccountDevicesTests.swift`

**Interfaces:**
- Produces: `final class APIToken: Model` (`api_tokens`: id, user_id → users ON DELETE CASCADE, name, token_hash
  unique, created_at, last_used_at); `struct APITokenService { issue(userID:name:now:) async throws -> (token: String,
  record: APIToken); authenticate(_ bearer: String, now: Date) async throws -> User; list(userID:) ; revoke(id:userID:);
  revoke(bearer:); deleteAll(userID:); deleteExpired(now:) -> Int }` (90 Tage ab `last_used_at`, `last_used_at`
  höchstens einmal pro Stunde schreiben); `actor AuthCodeStore { issue(userID:challenge:deviceName:now:) -> String;
  redeem(code:verifier:redirectURI:now:) throws -> (userID: UUID, deviceName: String) }`;
  `GET/POST /api/authorize?redirect_uri&state&code_challenge&code_challenge_method=S256&device_name` (nicht angemeldet →
  `/login?returnTo=…`; Seite „Gerät verbinden“ mit Gerätename und den Knöpfen Verbinden/Abbrechen; Ergebnis:
  Weiterleitung auf `dev.patmei.cookswifty:/auth?code=…&state=…` bzw. `error=access_denied`);
  `POST /v1/auth/token {code, code_verifier, redirect_uri}` → `{token, device: Device}`;
  `POST /v1/auth/logout` → 204 (beendet das eigene Token); `GET /v1/me` → `Me {id, displayName, username?, subject,
  isAdmin}`; `GET /v1/me/devices` → `[Device {id, name, createdAt, lastUsedAt?, current}]`;
  `DELETE /v1/me/devices/{id}` → 204 (fremde ID → 404).

- [ ] **Step 1: Failing tests:** `fullDeviceLogin` (authorize-Seite angemeldet → POST connect → Code → Token → `/v1/me`
  200), `notSignedInGoesToLogin`, `foreignRedirectURIRejected` (400, keine Weiterleitung), `wrongVerifierFails`,
  `codeWorksOnce`, `codeExpiresAfter60s`, `sessionCookieDoesNotOpenAPI` (401), `authorizePostNeedsOrigin` (403),
  `onlyHashStored`, `logoutEndsToken`, `revokedDeviceIs401`, `deletedUserTokenIs401`, `forceLogoutEndsTokens`,
  `devicesListMarksCurrent`, `cannotRevokeOthersDevice` (404), `expiredTokensAreDeleted`; Web: `accountListsDevices`,
  `accountRevokesDevice`.
- [ ] **Step 2–4:** FAIL → implementieren → PASS.
- [ ] **Step 5: Commit** `feat(api): connect devices through the browser and manage them`

### Task 3: Rezepte lesen

**Files:**
- Create: `Sources/App/API/APIHandler+Recipes.swift`; Modify: `openapi.yaml`, `RecipeService.swift` (Detail-Abfrage
  für API und Web teilen)
- Test: `Tests/AppTests/APIRecipesReadTests.swift`

**Interfaces:**
- Produces: `GET /v1/recipes?q&sort=newest|title|rating&cursor&limit` → `RecipePage {items: [RecipeSummary {id, title,
  imagePath?, myStars?, minutes?, servings?, createdAt}], nextCursor?}` (`cursor` = undurchsichtige Base64-Position in
  der sortierten Liste von `RecipeService.list`; unlesbar → 400 `invalid_input`); `GET /v1/recipes/random?q` →
  `{id}` oder 404; `GET /v1/recipes/{id}` → `Recipe {id, title, description?, servings?, prepMinutes?, cookMinutes?,
  totalMinutes?, source?, sourceLink?, ingredients: [Item {text, isHeading}], instructions: [Item], imagePath?,
  createdBy? {id, displayName}, createdAt, updatedAt, myStars?, comments: [Comment {id, author {id, displayName},
  text, createdAt, canDelete}], canDelete}`; `imagePath` = `/api/v1/recipes/{id}/image?v=<Dateiname ohne Endung>`;
  `GET /v1/recipes/{id}/image` → Bild mit echtem `Content-Type`, `nosniff`, `Cache-Control: private, max-age=31536000,
  immutable`; ohne Bild 404. `sourceLink` nur, wenn `RecipeService.webAddress` die Quelle als Web-Adresse anerkennt.

- [ ] **Step 1: Failing tests:** `listPagesThroughAll` (120 Rezepte, `limit=50` → 50/50/20, dann kein `nextCursor`),
  `listSearchAndSort`, `badCursorAndLimit` (400), `myStarsOnlyOwn`, `randomRespectsQuery`, `detailHasCommentsAndRights`,
  `plainTextSourceHasNoLink`, `imageServedWithType`, `noImage404`, `unknownRecipe404`, `requiresToken` (401).
- [ ] **Step 2–4:** FAIL → implementieren → PASS.
- [ ] **Step 5: Commit** `feat(api): list, search and read recipes`

### Task 4: Rezepte schreiben, Bild, Sterne, Kommentare

**Files:**
- Modify: `APIHandler+Recipes.swift`, `openapi.yaml`; Create: `Sources/App/API/APIUpload.swift` (Body bis zur Grenze
  sammeln, wie WatchSwifty)
- Test: `Tests/AppTests/APIRecipesWriteTests.swift`

**Interfaces:**
- Consumes: `RecipeService.create/update/delete/validate`, `ImageStore.save/claimTemporary/delete`,
  `RatingService.set`, `CommentService.add/delete`.
- Produces: `POST /v1/recipes` (`RecipeInput {title, description?, servings?, prepMinutes?, cookMinutes?,
  totalMinutes?, source?, ingredients: [Item], instructions: [Item], pendingImage?}`) → 201 `Recipe`;
  `PUT /v1/recipes/{id}` (gleicher Body ohne `pendingImage`) → `Recipe`; `DELETE /v1/recipes/{id}` → 204 (nur Ersteller
  oder Admin, sonst 403); `PUT /v1/recipes/{id}/image` (Body `application/octet-stream`, ≤ 10 MB, JPEG/PNG/WebP) → 204,
  altes Bild erst nach dem Speichern löschen; `DELETE /v1/recipes/{id}/image` → 204;
  *(Abweichung von der Spec „multipart“: ein roher Body ist für die App einfacher und braucht keinen
  Multipart-Parser; der Dateityp kommt ohnehin aus den ersten Bytes.)*
  `PUT /v1/recipes/{id}/rating {stars: 1–5 | null}` → `{stars?}`; `POST /v1/recipes/{id}/comments {text}` → 201
  `Comment`; `DELETE /v1/recipes/{id}/comments/{commentID}` → 204 (Autor oder Admin, sonst 403; Kommentar eines
  anderen Rezepts → 404). Validierungsfehler → 422 `invalid_input` mit der `message` aus `RecipeService.validate`.

- [ ] **Step 1: Failing tests:** `createAndRead`, `createWithPendingImage`, `invalidInput422`, `updateKeepsImage`,
  `deleteRights` (Fremder 403, Admin 204), `uploadReplacesImage` (altes Datei weg), `uploadRejectsHTML` (422),
  `uploadTooLarge` (413), `removeImage`, `ratingSetAndClear`, `ratingOutOfRange` (422), `commentAddAndDelete`,
  `deleteOthersComment403`, `commentOfOtherRecipe404`.
- [ ] **Step 2–4:** FAIL → implementieren → PASS.
- [ ] **Step 5: Commit** `feat(api): create and edit recipes, images, stars and comments`

### Task 5: Import

**Files:**
- Create: `Sources/App/API/APIHandler+Import.swift`; Modify: `openapi.yaml`, `URLImportController.swift` (Abruf +
  Parsen als `ImportService.proposal(for:by:)` herausziehen, Web nutzt es weiter), `FileImportController.swift`
  (Start eines Jobs als `ImportService.startJob(...)` teilen)
- Test: `Tests/AppTests/APIImportTests.swift`

**Interfaces:**
- Produces: `ImportService.proposal(for address: String) async throws -> ImportProposal` (Vorschlag = `RecipeInput`
  + `pendingImage?` + `duplicate? (id, title)` + `notes`; wirft `FetchError`/„kein Rezept“, die Web und API auf ihre
  Meldungen abbilden); `POST /v1/import/url {url}` → `ImportProposal {recipe: RecipeInput, pendingImage?, duplicate?
  {id, title}, notes: [ImportNoteKind]}` (legt nichts an; Fehler-Codes siehe Global Constraints);
  `POST /v1/import/file?filename=…` (Body `application/octet-stream`, ≤ 200 MB, hinter `ImportUploadLimit`) → 202
  `ImportJob {id, filename, status: reading|running|finished|failed, done?, total?, summary?, message?}`;
  `GET /v1/import/jobs/{id}` → `ImportJob` (fremder Job 404); `summary` = `{created: [{id, title}], skipped: [String],
  failed: [{title, reason}], notes: [{title, kind, detail?}]}`.

- [ ] **Step 1: Failing tests** (FakeResolver/FakeGetter wie `URLImportTests`): `urlProposalPrefills`,
  `urlProposalDoesNotCreate`, `urlBlockedAddress422Code`, `urlNoRecipeCode`, `proposalThenCreateClaimsImage`,
  `fileImportRunsAndReports`, `fileImportWhileRunning429`, `othersJob404`.
- [ ] **Step 2–4:** FAIL → implementieren → PASS (Web-Tests `URLImportTests`/`FileImportTests` bleiben grün).
- [ ] **Step 5: Commit** `feat(api): import from a web address or a file`

### Task 6: Admin

**Files:**
- Create: `Sources/App/API/APIHandler+Admin.swift`; Modify: `openapi.yaml`
- Test: `Tests/AppTests/APIAdminTests.swift`

**Interfaces:**
- Consumes: `AdminUsersService.list/setAdmin/forceLogout/delete` (409-Regeln unverändert).
- Produces: `GET /v1/admin/users` → `[AdminUser {id, displayName, subject, isAdmin, createdAt, lastLoginAt?}]`;
  `PUT /v1/admin/users/{id}/admin {isAdmin}` → `AdminUser`; `POST /v1/admin/users/{id}/logout` → 204;
  `DELETE /v1/admin/users/{id}` → 204; Nicht-Admin → 403 `forbidden`; Regelverstoß → 409 `conflict` mit Meldung.

- [ ] **Step 1: Failing tests:** `nonAdmin403OnEveryEndpoint`, `listUsers`, `grantAndRevoke`, `lastAdmin409`,
  `notYourself409`, `forceLogoutEndsSessionsAndTokens`, `deleteUser`.
- [ ] **Step 2–4:** FAIL → implementieren → PASS.
- [ ] **Step 5: Commit** `feat(api): manage users as admin`

### Task 7: Client-Library

**Files:**
- Create: `Sources/CookSwiftyClient/OpenValues.swift`; Modify: `Sources/CookSwiftyClient/openapi-generator-config.yaml`
  (`typeOverrides` für `ImportJobStatus`, `ImportNoteKind`)
- Test: `Tests/CookSwiftyClientTests/{OpenValuesTests, ClientRoundTripTests}.swift` (neues Test-Target ohne Vapor)

**Interfaces:**
- Produces: öffentliche Typen `ImportJobStatusValue`, `ImportNoteKindValue` (`RawRepresentable`, `Codable`, `static let
  known: [Self]`, `.unknown`-Erkennung über `isKnown`); Library-Produkt `CookSwiftyClient` (Typen + `Client`).

- [ ] **Step 1: Failing tests:** `knownListsMatchSpec` (liest die Enum-Werte aus `openapi.yaml` und vergleicht mit
  `known`), `unknownValueDecodes` (z. B. `"paused"`), `roundTripThroughFakeTransport` (`getVersion`, `listRecipes` mit
  JSON aus einer Fake-Transport-Antwort).
- [ ] **Step 2–4:** FAIL → implementieren → PASS.
- [ ] **Step 5: Commit** `feat(client): add the CookSwiftyClient library with open enum values`

### Task 8: Doku und Prüfung

**Files:**
- Create: `docs/app-api.md` (Englisch: Anmeldung der App Schritt für Schritt mit PKCE und Rücksprung-Adresse,
  Bearer, Fehlerformat und Codes, Seitenweise, Bilder, Import-Jobs, Kompatibilität `/api/v1`, Client einbinden)
- Modify: `README.md` (Link), `docs/releases.md` (`/api/v1` und `CookSwiftyClient` als stabile Schnittstellen),
  `CHANGELOG.md` (`## [Unreleased]` → `### Added`)

- [ ] **Step 1:** Doku schreiben.
- [ ] **Step 2:** Vorschau: `/api` ansehen, `/api/authorize` mit Test-Parametern bis „Gerät verbinden“ durchklicken
  (Weiterleitung an das App-Schema endet im Browser, das ist richtig), Konto-Seite mit verbundenem Gerät, `curl` gegen
  `/api/v1/version` und mit Token gegen `/api/v1/recipes`.
- [ ] **Step 3:** `swift test` → PASS. **Step 4: Commit** `docs: describe the app API`
