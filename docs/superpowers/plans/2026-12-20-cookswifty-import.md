# CookSwifty – Import Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rezepte per Web-Adresse (schema.org-Recipe in der Seite) und per Datei (schema.org-JSON, Mealie-JSON,
Mealie-ZIP einzeln und „Alle exportieren“) übernehmen, mit Bild, ohne stille Datenverluste.

**Architecture:** Drei reine Parser (Dauer/Text, schema.org, Mealie) erzeugen `ImportedRecipe`-Werte; ein
`SafeFetcher` lädt fremde Seiten und Bilder mit Schutz gegen Ziele im lokalen Netz; `ImportService` legt Rezepte an
(Dubletten, Bilder, Sterne, Kommentare) und liefert eine Zusammenfassung. Die Seite „Neues Rezept“ bekommt den
Umschalter „Von Hand · Von URL · Datei“. Der URL-Import füllt nur das Formular vor; gespeichert wird wie bisher.

**Tech Stack:** wie Plan 2; neu: `ZIPFoundation` (from 0.9.19, ZIP im Speicher, Linux-tauglich) und
`async-http-client` als direkte Abhängigkeit (Client ohne automatische Weiterleitungen).

**Spec:** `docs/superpowers/specs/2026-12-20-recipe-app-design.md`, Abschnitte „Import“, „Laden fremder Seiten“,
„Bilder“ und „Nachträge“ (Kommentare als Liste, eigene Sterne). Plan 3 von 4.

## Global Constraints

- Arbeit auf Branch `feature/import` von `dev`; Merge nach `dev` erst nach Bestätigung durch den Nutzer.
- Alle sichtbaren Texte über `Texts` (de **und** en), Logs Englisch (`info`: Import-Ergebnisse, `warning`: Abrufe, die
  scheitern, `debug`: Details).
- Grenzen aus der Spec: Abruf nur `http`/`https`, Timeout 10 s, HTML ≤ 5 MB, Bild ≤ 10 MB, ≤ 5 Weiterleitungen,
  keine Ziele in Loopback-, privaten, Link-Local-, CGNAT-, Multicast- oder ULA-Bereichen (auch nach Weiterleitung);
  Upload ≤ 200 MB, entpackt zusammen ≤ 1 GB, einzelne JSON-Datei ≤ 5 MB; ZIP-Einträge nur im Speicher.
- Vorläufige Bilder des URL-Imports höchstens 1 Stunde.
- Dubletten: gleiche Quell-URL, ohne URL gleicher Titel (ohne Groß-/Kleinschreibung) → beim Datei-Import
  überspringen, beim URL-Import nur Hinweis.
- Mealie: Durchschnitt `rating` > 0 → auf ganze Sterne gerundet die **eigene** Bewertung des Importierenden;
  `comments[]` → Kommentare (mit Mealie-Datum) des Accounts mit gleichem `username` (ohne Groß-/Kleinschreibung),
  sonst gezählt und in der Zusammenfassung genannt.
- Testdaten sind selbst geschrieben (kein kopiertes HTML fremder Seiten); ZIPs werden im Test im Speicher gebaut.

## Review Focus

1. **Weiterleitung ins Heimnetz:** öffentliche Adresse leitet auf `http://192.168.1.1/` oder `http://localhost` um →
   abgelehnt, kein zweiter Abruf → Test in Task 1.
2. **ZIP-Pfadtricks und Zip-Bombe:** Einträge `../../etc/passwd`, sehr große entpackte Größe → nichts auf die Platte,
   Abbruch mit Meldung → Tests in Task 4.
3. **Kaputte oder fremde Daten:** Seite ohne Rezept, JSON-LD mit Syntaxfehler neben gültigem Block, Mealie-JSON ohne
   Titel → klare Meldung bzw. „fehlerhaft“ in der Zusammenfassung, Rest läuft weiter → Tests in Task 3–5.
4. **Erneuter Import derselben Datei:** nichts doppelt → Test in Task 5.
5. **Nicht übernommene Teile werden genannt:** unlesbare Zeit, fehlendes Bild, Kommentar ohne Account → Hinweis in der
   Zusammenfassung → Test in Task 5.

---

### Task 1: Abhängigkeiten und sicherer Abruf

**Files:**
- Modify: `Package.swift` (Produkte `ZIPFoundation`, `AsyncHTTPClient`; Test-Target `resources: [.copy("Fixtures")]`)
- Create: `Sources/App/Import/SafeFetcher.swift`
- Test: `Tests/AppTests/SafeFetcherTests.swift`, Support `Tests/AppTests/Support/FakeFetch.swift`

**Interfaces:**
- Produces:
  - `protocol HostResolver: Sendable { func addresses(for host: String) async throws -> [String] }`, `struct SystemHostResolver` (getaddrinfo)
  - `protocol HTTPGetter: Sendable { func get(_ url: URL, maxBytes: Int) async throws -> FetchResponse }` mit
    `struct FetchResponse { status: UInt; headers: [String: String] (Keys klein); body: Data }`; `struct AHCGetter`
    (eigener `HTTPClient` ohne Weiterleitungen, Timeout 10 s, Browser-`User-Agent`, bricht beim Überschreiten von
    `maxBytes` ab)
  - `enum FetchError: Error, Equatable { case invalidURL, blockedAddress, tooManyRedirects, tooLarge, httpStatus(UInt), unreachable }`
  - `struct SafeFetcher: Sendable { init(resolver: any HostResolver, getter: any HTTPGetter); func fetch(_ url: URL, maxBytes: Int) async throws -> (finalURL: URL, response: FetchResponse) }`
    – prüft Schema und Adressen **vor jedem** Abruf, folgt 301/302/303/307/308 selbst (relative `Location` gegen
    die aktuelle URL), höchstens 5-mal
  - `static func isBlocked(_ ip: String) -> Bool` (IPv4: 0/8, 10/8, 100.64/10, 127/8, 169.254/16, 172.16/12,
    192.168/16, 224/4, 240/4; IPv6: `::`, `::1`, `fc00::/7`, `fe80::/10`, `ff00::/8`, IPv4-gemappte nach IPv4-Regeln)
  - `extension Application { var fetcher: SafeFetcher }` (Live: SystemHostResolver + AHCGetter; Tests ersetzen ihn)
  - Test-Helfer: `FakeResolver` (Host → IPs), `FakeGetter` (URL → Antwort, zeichnet Abrufe auf)

- [ ] **Step 1: Failing tests** `SafeFetcherTests`: `blocksPrivateAndLocalAddresses` (Tabelle der Bereiche oben +
  `8.8.8.8`/`2606:4700::1` erlaubt), `rejectsNonHTTPSchemes` (`file:`, `ftp:`, `javascript:` → `.invalidURL`),
  `followsRedirectsUpToFive` (6. → `.tooManyRedirects`), `redirectToPrivateAddressIsBlocked` (öffentlich → 302
  `http://intranet.local/` mit IP `192.168.1.10` → `.blockedAddress`, Getter nur einmal aufgerufen),
  `relativeLocationResolved`, `httpErrorStatus` (404 → `.httpStatus(404)`), `hostWithAnyBlockedAddressIsBlocked`
  (eine öffentliche + eine private IP → blockiert).
- [ ] **Step 2:** `swift test --filter SafeFetcherTests` → FAIL.
- [ ] **Step 3:** Implementieren; `AHCGetter` und `SystemHostResolver` ohne Netz-Test (nur Kompilat), Shutdown des
  eigenen `HTTPClient` über einen `LifecycleHandler`.
- [ ] **Step 4:** PASS. **Step 5: Commit** `feat(import): fetch external pages without reaching the local network`

### Task 2: Zeiten und Texte

**Files:**
- Create: `Sources/App/Import/ImportText.swift`
- Test: `Tests/AppTests/ImportTextTests.swift`

**Interfaces:**
- Produces:
  - `enum ImportText { static func minutes(_ value: Any?) -> Int?; static func plain(_ html: String) -> String; static func strings(_ value: Any?) -> [String] }`
    – `minutes`: ISO 8601 (`PT1H30M`, `P0DT45M`, `PT90M`), Zahl (= Minuten), String mit Zahl, Freitext de/en
    („1 Stunde 30 Minuten“, „1 Std. 30 Min.“, „90 min“, „1 hour 30 minutes“, „2 hrs“), `{minValue}`, Array (erstes
    lesbares); nicht lesbar → nil. `plain`: Tags raus, `<br>`/`</p>` → Zeilenumbruch, Entities
    (`&amp; &lt; &gt; &quot; &#39; &nbsp; &#NNN; &#xHH;`) auflösen, Leerraum je Zeile zusammenfassen, trimmen.
    `strings`: String, Array von Strings, `{textValue}`/`{text}`/`{name}` → Liste.

- [ ] **Step 1: Failing tests** `ImportTextTests`: `isoDurations`, `numbersAreMinutes`, `germanAndEnglishFreeText`,
  `unreadableIsNil` („etwas Geduld“ → nil), `htmlToPlainText` (`"Ofen <b>vorheizen</b>&nbsp;&amp; fetten.<br>Dann…"`),
  `stringsFromShapes`.
- [ ] **Step 2–4:** FAIL → implementieren → PASS. **Step 5: Commit** `feat(import): read durations and text from imported data`

### Task 3: schema.org-Parser

**Files:**
- Create: `Sources/App/Import/ImportedRecipe.swift`, `Sources/App/Import/SchemaRecipeParser.swift`
- Create: `Tests/AppTests/Fixtures/import/schema-graph.html`, `schema-array.json`, `schema-sections.html`
- Test: `Tests/AppTests/SchemaRecipeParserTests.swift`

**Interfaces:**
- Produces:
  - `struct ImportedRecipe: Sendable, Equatable { var input: RecipeInput; var imageURLs: [URL]; var imageData: Data?; var createdAt: Date?; var stars: Int?; var comments: [ImportedComment]; var notes: [ImportNote] }`
  - `struct ImportedComment: Sendable, Equatable { let username: String?; let text: String; let createdAt: Date? }`
  - `enum ImportNote: Sendable, Equatable { case timeUnreadable, imageMissing, commentWithoutAccount(String) }`
  - `enum SchemaRecipeParser { static func recipes(inHTML html: String, pageURL: URL) -> [ImportedRecipe]; static func recipes(inJSON data: Data, pageURL: URL?) -> [ImportedRecipe] }`
    – alle `<script type="application/ld+json">`-Blöcke (einzeln parsen, kaputte überspringen), darin Objekte, Arrays,
    `@graph`; `@type`/`type` String oder Array mit „Recipe“; Abbildung laut Spec („Abbildung schema.org → Rezept“):
    `recipeInstructions` als String, Array, `HowToStep`, `HowToSection` (→ Überschrift), Index-Objekt; `image` als
    String, Array, `ImageObject`, `@id`-Verweis (relativ gegen `pageURL`); `recipeYield` längster Text; Quelle `url`
    sonst `pageURL`; `aggregateRating` ignoriert; Zeit nicht lesbar → `notes += .timeUnreadable`.

- [ ] **Step 1: Failing tests** `SchemaRecipeParserTests`: `graphWithRecipeNode` (Titel, 6 Zutaten, Schritte, Bild
  absolut, Zeiten 15/40, Portionen „4 Portionen“ aus `["4", "4 Portionen"]`), `typeAsArray`, `howToSectionsBecomeHeadings`,
  `instructionsAsSingleString`, `brokenBlockSkipped`, `imageObjectAndRelativeURL`, `noRecipeGivesEmpty`,
  `htmlInTextsIsStripped`, `jsonFileArray` (zwei Rezepte), `unreadableTimeIsNoted`.
- [ ] **Step 2–4:** FAIL → implementieren → PASS. **Step 5: Commit** `feat(import): read schema.org recipes from pages and JSON`

### Task 4: Mealie-Parser und ZIP

**Files:**
- Create: `Sources/App/Import/MealieRecipeParser.swift`, `Sources/App/Import/ImportArchive.swift`
- Create: `Tests/AppTests/Fixtures/import/mealie-camel.json`, `mealie-snake.json`
- Test: `Tests/AppTests/MealieParserTests.swift`, `ImportArchiveTests.swift`

**Interfaces:**
- Produces:
  - `enum MealieRecipeParser { static func isMealie(_ object: [String: Any]) -> Bool; static func recipe(from object: [String: Any]) -> ImportedRecipe? }`
    – camelCase **und** snake_case; Abbildung laut Spec („Abbildung Mealie → Rezept“), `notes[]` an die
    Beschreibung, Zutaten `display` → `originalText` → zusammengesetzt, `title` → Überschrift, Zeiten aus
    `*TimeSeconds` sonst Freitext (`performTime`/`cookTime`/`cook_time` → Kochzeit), `rating` → `stars`
    (gerundet, nur > 0), `comments[]` → `ImportedComment` (`user.username`, `createdAt`), `dateAdded`/`createdAt`.
    Ohne Titel → nil.
  - `struct ImportFile { static func read(_ data: Data, filename: String) throws -> [ImportedRecipe] }`
    – erkennt am Inhalt: ZIP (`PK\u{3}\u{4}`), sonst JSON (≤ 5 MB): Mealie-Objekt, schema.org (Task 3), Array davon.
    ZIP: flaches Format (`<slug>.json` + `original.webp`) und Bulk (`recipes/<slug>/<slug>.json` +
    `recipes/<slug>/images/original.webp`); Bild je Rezept aus dem gleichen Ordner; nur Einträge lesen, deren Pfad
    eines dieser Muster trifft; Summe der entpackten Größen > 1 GB → `ImportError.tooLarge`; unbekanntes Format →
    `ImportError.unknownFormat`.
  - `enum ImportError: Error, Equatable { case unknownFormat, tooLarge, unreadable }`

- [ ] **Step 1: Failing tests** `MealieParserTests`: `camelCaseExport`, `snakeCaseExport` (gleiches Ergebnis),
  `ingredientFallbacksAndSections`, `secondsWinOverFreeText`, `legacyCookTime`, `ratingRoundsToStars` (4.4 → 4,
  4.5 → 5, 0 → nil), `commentsWithUsernames`, `notesAppendedToDescription`, `missingTitleIsNil`.
  `ImportArchiveTests` (ZIPs im Test mit ZIPFoundation im Speicher gebaut): `singleRecipeZip`, `bulkExportZip` (3
  Rezepte, 2 mit Bild), `pathTricksIgnored` (`../../etc/passwd`, absolute Pfade → nicht gelesen, nichts auf der Platte),
  `sizeLimit` (Einträge mit großer `uncompressedSize` → `.tooLarge`), `plainJSONFile`, `unknownFormat` (Text-Datei).
- [ ] **Step 2–4:** FAIL → implementieren → PASS. **Step 5: Commit** `feat(import): read Mealie exports and ZIP files`

### Task 5: ImportService

**Files:**
- Create: `Sources/App/Import/ImportService.swift`
- Test: `Tests/AppTests/ImportServiceTests.swift`

**Interfaces:**
- Consumes: Tasks 1–4; `RecipeService.create`, `RatingService.set`, `CommentService.add`, `ImageStore.save`
- Produces:
  - `struct ImportSummary: Sendable, Equatable { var created: [(id: UUID, title: String)]; var skipped: [String]; var failed: [(title: String, reason: String)]; var notes: [(title: String, note: ImportNote)] }`
    (als Struct mit Arrays aus kleinen `struct`s, damit `Equatable` geht)
  - `struct ImportService { func importFile(_ data: Data, filename: String, by user: User) async throws -> ImportSummary; func existing(sourceURL: String?, title: String) async throws -> Recipe? }`
    – je Rezept: Dublette → `skipped`; `RecipeService.validate` scheitert → `failed` mit Grund, weiter; Bild aus
    `imageData` speichern (ungültig → Note `imageMissing`), sonst bei genau einem Rezept aus `imageURLs` laden (über
    `SafeFetcher`, ≤ 10 MB; Fehler → Note); `createdAt` übernehmen; `stars` → eigene Bewertung; Kommentare → passender
    Account (`username`, ohne Groß-/Kleinschreibung) mit Mealie-Datum, sonst Note `commentWithoutAccount(name)`.
    Log `info`: „Import by <name>: N created, M skipped, K failed“.
  - `extension Request { var importer: ImportService }`

- [ ] **Step 1: Failing tests** `ImportServiceTests`: `importsMealieBulkWithImagesStarsAndComments` (Kommentar von
  „anna“ landet bei Anna mit Mealie-Datum, von „unbekannt“ → Note), `secondImportSkipsEverything`,
  `duplicateByTitleWithoutSource`, `invalidRecipeFailsOthersContinue` (Titel mit 300 Zeichen → failed),
  `singleSchemaJSONDownloadsImage` (FakeGetter liefert JPEG), `imageDownloadFailureIsNoted`, `starsAreTheImportersOwn`.
- [ ] **Step 2–4:** FAIL → implementieren → PASS. **Step 5: Commit** `feat(import): create recipes from imports with a summary`

### Task 6: Import per Web-Adresse

**Files:**
- Modify: `Sources/App/Recipes/ImageStore.swift` (vorläufige Bilder), `RecipesController.swift`,
  `Web/Pages/RecipeFormPage.swift`, `configure.swift` (Aufräumen), `Texts*.swift`
- Create: `Sources/App/Web/Components/NewRecipeTabs.swift`
- Test: `Tests/AppTests/URLImportTests.swift`

**Interfaces:**
- Produces:
  - `ImageStore`: `func saveTemporary(_ data: Data, texts: Texts) throws -> String` (Ordner `<images>/pending`, gleiche
    Prüfungen), `func claimTemporary(_ name: String) -> String?` (verschiebt nach `images`, nil wenn fehlend/ungültig),
    `func deleteTemporary(olderThan: TimeInterval, now: Date) -> Int` (beim Start und stündlich, nur `serve`)
  - `RecipeForm.pendingImage: String?` (verstecktes Feld); `save` übernimmt ein vorläufiges Bild, wenn kein neues
    hochgeladen wurde
  - Routen: `GET /recipes/new?from=url` (Feld „Adresse“), `POST /recipes/import-url` (Formular `url`): Abruf (HTML
    ≤ 5 MB) → `SchemaRecipeParser` → erstes Rezept → Bild vorläufig laden → `RecipeFormPage` vorbefüllt (neues
    Rezept, Status 200) mit Hinweis „Bitte prüfen und speichern.“ und ggf. „Dieses Rezept gibt es schon:“ + Link;
    Fehler → gleiche Seite mit Meldung (422): kein Rezept gefunden (`texts.noRecipeFound`), nicht erreichbar,
    blockiert (`texts.addressNotAllowed`), zu groß
  - `NewRecipeTabs(active: .manual|.url|.file, texts:)` – Umschalter im B-Stil über dem Formular (Links auf
    `/recipes/new`, `?from=url`, `?from=file`); beim Bearbeiten nicht gezeigt
  - Log: `info` „URL import by <name>: <host> → <title>“, `warning` „URL import failed for <host>: <reason>“

- [ ] **Step 1: Failing tests** `URLImportTests` (FakeResolver/FakeGetter im `withTestApp`): `tabsOnNewRecipePage`,
  `urlFormPrefillsRecipe` (Titel, Zutaten-Text mit `# Teig`, Quelle, `pendingImage` gesetzt, Bild unter `pending`),
  `savingClaimsPendingImage` (Bild danach unter `images`, `pending` leer), `pageWithoutRecipeShowsMessage`,
  `localAddressRejected`, `duplicateSourceShowsHint`, `pendingImagesExpire` (älter als 1 h → gelöscht),
  `foreignPendingNameIgnored` (`../x` → kein Bild).
- [ ] **Step 2–4:** FAIL → implementieren → PASS. **Step 5: Commit** `feat(import): prefill a new recipe from a web address`

### Task 7: Import per Datei

**Files:**
- Modify: `RecipesController.swift`, `Texts*.swift`
- Create: `Sources/App/Web/Pages/ImportPage.swift` (Upload + Zusammenfassung)
- Test: `Tests/AppTests/FileImportTests.swift`

**Interfaces:**
- Produces:
  - `GET /recipes/new?from=file` (Upload-Feld `accept=".json,.zip,application/json,application/zip"`, Erklärung mit
    `DocsLink`-artigem Link auf `docs/import.md`), `POST /recipes/import-file` (`body: .collect(maxSize: "200mb")`)
    → Zusammenfassung: Anzahl angelegt (Links), übersprungen, fehlerhaft mit Grund, Hinweise; Fehler der Datei
    (`unknownFormat`, `tooLarge`, `unreadable`) → Upload-Seite mit Meldung (422)
- [ ] **Step 1: Failing tests** `FileImportTests`: `uploadMealieZipShowsSummary`, `unknownFileShowsMessage`,
  `secondUploadReportsSkipped`, `requiresLogin`, `postWithoutOriginRejected`.
- [ ] **Step 2–4:** FAIL → implementieren → PASS. **Step 5: Commit** `feat(import): import Mealie and JSON files with a summary`

### Task 8: Doku und Prüfung

**Files:**
- Create: `docs/import.md` (Englisch: Web-Adresse; Mealie „Herunterladen“ einzeln und „Alle exportieren“ unter
  Datenverwaltung → Rezepte; was übernommen wird und was nicht; Sterne/Kommentare; Dubletten; Reverse-Proxy-Grenze)
- Modify: `README.md` (Link), `CHANGELOG.md` (`## [Unreleased]` → `### Added`), `docs/installation.md` (Upload 200 MB)

- [ ] **Step 1:** Doku schreiben.
- [ ] **Step 2:** Vorschau: URL-Import mit einer echten Rezeptseite (vom Nutzer genannt, z. B. Chefkoch) – Formular
  vorbefüllt mit Bild; ein selbst gebautes Mealie-ZIP hochladen; Zusammenfassung prüfen; Handy 375 px und Desktop,
  hell/dunkel.
- [ ] **Step 3:** `swift test` → PASS. **Step 4: Commit** `docs: describe importing recipes`
