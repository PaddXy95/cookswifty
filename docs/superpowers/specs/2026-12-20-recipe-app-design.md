# CookSwifty – Rezept-App, und OIDC-Package (Design)

Stand: 2026-12-20 · Status: zur Freigabe · Eigenständige App; teilt mit WatchSwifty den Stack, das Vorgehen bei
Build/Release und das neue OIDC-Package. Liegt hier, weil das Package aus WatchSwifty-Code entsteht und WatchSwifty
es später nutzen soll.

**Warum:** Der Nutzer verwendet Mealie und ist genervt davon, dass immer mehr dazukommt (KI, Haushalte, …), das ihn
nicht interessiert. Er will einen **dead simple** Rezeptspeicher: Rezept, Bild, Bewertung, Kommentar. Rezepte kommen
per Formular, per URL oder als Import (u. a. aus Mealie) hinein. Anmeldung nur über OIDC, wie in Dirl
(`nexus421/Dirl`). Der OIDC-Teil von WatchSwifty wird dafür ein Package; WatchSwifty selbst bleibt vorerst
unverändert.

## Entschieden (vom Nutzer)
1. **Ein Rezept besteht aus:** Rezept (Zutaten, Zubereitung), Bild, kleine Bewertung, Kommentar. Mehr nicht.
2. **Rezepte anlegen:** von Hand über ein Formular, per URL (schema.org-Recipe) und als JSON-Import aus anderen
   Diensten wie Mealie.
3. **Nur OIDC, kein Passwort.** Vorbild für Konfiguration ist Dirl. **Keine Freigabe in der App:** Wen der Provider
   durchlässt (z. B. weil er die Gruppe hat), der hat Zugang – fertig.
4. **Eine gemeinsame Sammlung:** Alle Accounts sehen alle Rezepte. Keine Haushalte, Gruppen oder Freigaben.
5. **Bewertung und Kommentar pro Person:** Jeder vergibt eigene Sterne und schreibt seinen eigenen Kommentar.
6. **Ansatz A:** neue App auf dem WatchSwifty-Stack plus ein **schlankes OIDC-Package**, das nur das Protokoll
   enthält. Jede App behält ihre eigene Account-Logik (s. „Ansätze“).
7. **WatchSwifty bleibt vorerst unverändert**; die Umstellung auf das Package ist ein späteres, eigenes Vorhaben.
8. **Mealie-Bewertungen:** Der Durchschnitt aus dem Export wird, auf ganze Sterne gerundet, die Bewertung des
   importierenden Accounts. Kommentare gehen an den Account mit demselben Benutzernamen; was nicht zuzuordnen ist,
   nennt die Zusammenfassung.
9. **Package-Hosting:** öffentliches GitHub-Repo neben `PaddXy95/watchswifty`, MIT-Lizenz wie WatchSwifty.
10. **Name:** CookSwifty.
11. **Zufälliges Rezept** per Button.
12. **Oberfläche Deutsch und Englisch**, für die ganze Instanz per Umgebungsvariable einstellbar.
13. **Build über GitHub, Betrieb in Docker – exakt wie WatchSwifty.**
14. **Bildschirm wach halten** beim Kochen, gleich in Version 1.
15. **Vernünftig auf Mobilgeräten** – das Handy in der Küche ist der Hauptfall.
16. **JSON-API für eine App** gleich mitbauen (die App selbst ist nicht Teil dieses Vorhabens).

## Ziele, Nicht-Ziele, Anti-Ziele
**Ziele**
- Ein Rezept per URL in wenigen Sekunden übernehmen, inklusive Bild, und danach nachbearbeiten können.
- Die eigene Mealie-Sammlung in einem Rutsch übernehmen (Bilder inklusive).
- Rezepte schnell wiederfinden (Suche) und in der Küche gut auf dem Handy lesen, ohne dass der Bildschirm ausgeht.
- Login nur über den vorhandenen OIDC-Provider; keine Passwörter in der App.
- Eine stabile, versionierte App-API (`/api/v1`) mit generiertem Swift-Client, wie bei WatchSwifty.

**Nicht-Ziele** (bewusst weggelassen)
- Tags, Kategorien, Kochbücher, Sammlungen, Favoriten-Listen.
- Einkaufslisten, Essensplanung, Nährwerte, Portionen umrechnen, strukturierte Zutaten (Menge/Einheit/Lebensmittel).
- KI-Funktionen jeder Art (auch kein „Rezept aus Foto erkennen“).
- Haushalte, Gruppen, private Rezepte, Freigaben, öffentliche Rezeptlinks.
- Passwörter, Mail (Einladungen, Benachrichtigungen), mehrere OIDC-Provider.
- Die iOS-App selbst (nur die API und der Client-Library-Teil dafür).
- Sprache pro Nutzer oder automatisch nach Browser; weitere Sprachen als Deutsch und Englisch.
- Mehrere Bilder pro Rezept, Bilder pro Schritt, Videos.
- Eigener Export (Sicherung = Volume kopieren; s. „Später“).
- Andere Importformate als schema.org-Recipe und Mealie (Paprika, Tandoor, Chefkoch-Export …).

**Anti-Ziele** (wäre ein Fehlschlag, auch wenn es technisch funktioniert)
- Die App wächst wieder zu einem Mealie heran: Jede neue Funktion muss sich gegen „dead simple“ rechtfertigen.
- Ein Import, der still Daten verliert (Zutaten, Schritte oder Bild fehlen, ohne dass es auffällt).
- Auf dem Handy nur „irgendwie benutzbar“: horizontales Scrollen, winzige Tap-Flächen, abgeschnittene Formulare.
- Das OIDC-Package wird so allgemein gebaut, dass es WatchSwifty-Konzepte (User-Modell, Seiten, Settings-Tabelle)
  kennt oder für die Rezept-App verbogen werden muss.
- Web und API verhalten sich unterschiedlich (eigene Logik pro Eingang statt gemeinsamer Services).

## Ansätze
**A. Neue App + schlankes OIDC-Package (gewählt).** Ein eigenes Package enthält nur das allgemeine OIDC-Protokoll
(Discovery, JWKS, Token-Tausch, ID-Token-Prüfung, Flow-Cookie, Verschlüsselung). Die Rezept-App baut ihre Accounts
(User, Sessions, Login-Seiten, Admin) selbst. *Vorteil:* kleines Package, das WatchSwifty später ohne
Umbau übernehmen kann. *Nachteil:* Login-Seiten und Account-Logik existieren in beiden Apps ähnlich.

**B. Auth-Code kopieren, Package später.** Am schnellsten, aber das gewünschte Package kommt erst später und der Code
driftet bis dahin auseinander. Verworfen.

**C. Komplettes Account-Package** (User-Modell, Sessions, Seiten, Admin). Meiste Wiederverwendung, aber WatchSwiftys
User hat viele eigene Felder (TMDB-Token, E-Mail, Passwort, Webhook, Benachrichtigungen); das Package bräuchte viele
Erweiterungspunkte. Für zwei Apps zu viel Aufwand. Verworfen.

## Teil 1: OIDC-Package „OIDCKit“ (Arbeitstitel)

### Zweck und Grenze
Das Package kann eine OpenID-Connect-Anmeldung (Authorization Code Flow mit PKCE) gegen **einen** Provider sicher
durchführen und liefert am Ende eine geprüfte Identität (`issuer`, `subject`, optionale Profil-Claims). Was die App
mit dieser Identität macht (Account suchen, anlegen, verknüpfen), ist **nicht** Teil des Packages.

**Im Package** (aus WatchSwifty `Sources/App/Auth/OIDC/` und `Auth/TokenCipher.swift` übernommen und entkoppelt):
- `OIDCProvider` (Protokoll) und `LiveOIDCProvider` (Discovery mit Cache, JWKS mit Neuladen bei unbekanntem `kid`,
  Token-Tausch inkl. `client_secret_basic`/`client_secret_post` nach Discovery). Neu: optionale zusätzliche
  Parameter für die Authorization-URL (z. B. `prompt=login`) und konfigurierbare Scopes (Standard
  `openid profile email`).
- `OIDCTransport` und `VaporOIDCTransport` (10 s Timeout), `formEncode`.
- `OIDCKeySet`, `OIDCTokenValidator` (nur asymmetrische Algorithmen, `iss`, `aud`/`azp`, `exp`/`iat` mit 60 s
  Toleranz, `nonce`, `sub`).
- `OIDCIdentity`, `OIDCError` (Fälle und `logDescription`; **ohne** UI-Texte – die liefert die App in ihrer
  Sprache), `OIDCCheck`, `OIDCDiscovery`.
- `OIDCConfig` (Issuer, Client-ID, Secret, Redirect-URL, Anzeigename, `matchesIssuer`, `canonicalOrigin`); die
  Origin-Normalisierung, die heute in `OriginCheckMiddleware.normalizeOrigin` steckt, kommt als freie Funktion mit.
- PKCE-Helfer (Verifier, S256-Challenge, zufällige `state`/`nonce`), `OIDCUsedStates` (Replay-Schutz).
- Ein **generisches Flow-Cookie**: `state`, `nonce`, `verifier`, `startedAt`, `returnTo`, geparkte Identität
  (`pending`, `pendingAt`) und ein app-eigener Teil `Extra: Codable & Sendable` (WatchSwifty legt dort später
  `intent`, `userID`, `linkToken`, `inviteToken` ab). Cookie-Name und Pfad gibt die App vor; Lebensdauer 10 Minuten,
  versiegelt, HttpOnly, SameSite=Lax, Secure bei HTTPS.
- `TokenCipher` (AES-GCM, Präfix) und das Laden des Schlüssels (`TOKEN_KEY` / `TOKEN_KEY_FILE` / generierte Datei);
  **ohne** WatchSwiftys Durchreichen von unverschlüsseltem Altbestand (das bleibt in WatchSwifty).
- Ein zweites Library-Produkt `OIDCKitTesting` mit `FakeOIDCProvider`, `OIDCTestKeys` und `FakeOIDCTransport`, damit
  beide Apps ihre Login-Abläufe ohne echten Provider testen.

**Nicht im Package:** User-Modell, Sessions, Seiten/HTML, Controller und Routen, Account-Anlage,
Speicherung von Einstellungen, Admin-Oberfläche, CLI-Befehle, UI-Texte.

### Regeln
- Abhängigkeiten nur Vapor, JWTKit, swift-crypto; keine Fluent-, Elementary- oder App-Typen.
- Öffentliche API ist `public` und dokumentiert; Swift 6, dieselben Upcoming Features wie WatchSwifty.
- Die Tests aus WatchSwifty, die diese Teile abdecken (Token-Prüfung, JWKS, Provider, Flow-Cookie, Cipher), ziehen
  mit ins Package. CI: `swift test` bei PRs und Pushes.
- Öffentliches Repo unter `PaddXy95`, MIT, Versionen per Tag (SemVer). Während der Entwicklung bindet die App es
  lokal per `path:` ein (nie so committet), danach per Tag.
- Der WatchSwifty-Code bleibt in diesem Vorhaben unangetastet. Das Package muss so geschnitten sein, dass
  WatchSwiftys bestehende Abläufe (Login, Verknüpfen, Reauth, Link-Token, Einladung) später allein über `Extra` und
  eigene Controller abbildbar sind.

## Teil 2: Die Rezept-App CookSwifty

### Stack und Aufbau
Wie WatchSwifty: Swift 6, Vapor 4, Fluent/SQLite, serverseitiges HTML mit Elementary + htmx, kein JS-Build (kleine
Inline-Skripte erlaubt), Docker-Image. Code, Kommentare und Doku auf Englisch. Tests mit Swift Testing und einem
`withTestApp`-Helfer wie in WatchSwifty.

**Zwei Eingänge, gemeinsame Services** (wie WatchSwifty): Web-Controller und API-Handler rufen dieselben Services
(Rezepte, Bewertungen, Import, Zugang); neue Regeln kommen in den Service, nie in einen Eingang allein.

### Sprache (de/en)
- `APP_LANGUAGE=de|en`, Standard `de`. Gilt für die ganze Instanz: Oberfläche, Fehlermeldungen, Flash-Meldungen,
  Seitentitel, Datums- und Zahlenformat, `lang`-Attribut, die `message` der API-Fehler. Ungültiger Wert: Start bricht
  mit klarer Meldung ab.
- Alle sichtbaren Texte stehen in einer Texttabelle pro Sprache (ein Swift-Typ mit einer Eigenschaft je Text oder
  ein String Catalog – *Entscheidung des Umsetzers*); kein sichtbarer Text direkt im Seiten-Code. Ein Test stellt
  sicher, dass beide Sprachen jeden Schlüssel haben.
- Was nicht übersetzt wird: Rezeptinhalte, API-Fehler-`code`s, Logs (Englisch).

### Datenmodell
- `users`: id, oidc_issuer + oidc_subject (zusammen eindeutig), display_name (aus `name`, sonst
  `preferred_username`, sonst `email`, bereinigt: ohne Steuerzeichen, höchstens 80 Zeichen; bei jedem Login
  aktualisiert), username (aus `preferred_username`, für den Kommentar-Abgleich beim Mealie-Import), is_admin,
  created_at, last_login_at.
- `sessions`: wie WatchSwifty (nur Fingerprint des Cookies gespeichert, 30 Tage gleitend, höchstens 7 Tage nach der Anmeldung – Nachtrag Security-Review).
- `api_tokens`: wie WatchSwifty (Geräte-Tokens `cs_…`, nur Hash gespeichert, 90 Tage gleitend, Name des Geräts).
- `recipes`: id, title, description (optional), ingredients (Liste von Zeilen; eine Zeile kann eine
  Abschnittsüberschrift sein), instructions (Liste von Schritten; ein Schritt kann eine Abschnittsüberschrift sein),
  servings (Freitext, optional), prep_minutes, cook_minutes, total_minutes (optional), source_url (optional),
  image_file (optional), created_by (User, wird nach Löschen des Users leer), created_at, updated_at.
- `recipe_ratings`: recipe_id, user_id, stars (1–5, optional), comment (optional), updated_at; eindeutig pro
  (Rezept, User). Ein Kommentar ohne Sterne ist erlaubt und umgekehrt; sind beide leer, wird die Zeile gelöscht.

Zutaten und Schritte werden als JSON-Array in der Rezeptzeile gespeichert (es fragt nichts außer der Suche darauf ab).

### Accounts und Zugang (nur OIDC)
**Konfiguration** nur per Umgebungsvariablen (es gibt ohne Login keine Oberfläche, um sie einzustellen):
`PUBLIC_URL` (Adresse im Browser, ergibt die Redirect-URL `<PUBLIC_URL>/auth/callback` und die einzige akzeptierte
`Origin`), `OIDC_ISSUER`, `OIDC_CLIENT_ID`, `OIDC_CLIENT_SECRET` bzw. `OIDC_CLIENT_SECRET_FILE`, optional
`OIDC_NAME` (Anzeigename, Standard „SSO“), `OIDC_SCOPES`, `OIDC_FORCE_REAUTH` (Standard `false`, sonst
`prompt=login`), `ADMIN_SUBJECTS` (Notfall-Liste von `sub`-Werten). Fehlende oder ungültige Pflichtwerte: Start bricht
mit klarer Meldung ab. Ein Befehl `check-config` prüft die Werte und die Discovery und beendet sich.

**Zugang regelt allein der Provider:** Er schränkt den Client ein (z. B. auf eine Gruppe „cookswifty“; die Doku
erklärt das für Pocket ID, Authentik, Keycloak). CookSwifty prüft keine Gruppe und kennt keine Freigabe:
- **Jeder, den der Provider durchlässt,** bekommt beim ersten Login automatisch einen Account und ist drin.
- **Der allererste Account** ist Admin, außer `ADMIN_SUBJECTS` ist gesetzt. Die dort genannten `sub`-Werte sind
  immer Admin (bei jedem Login durchgesetzt, in der Oberfläche nicht entziehbar) – Notzugang, falls kein Admin mehr
  übrig ist oder der Provider gewechselt wurde. Weitere Admins ernennt ein Admin unter Admin → Benutzer.
- **Bekannter Account:** wird angemeldet, Anzeigename aktualisiert.
- Ohne Login sind nur die Login-Seite, der Callback und statische Dateien erreichbar.
- Die Doku sagt deutlich: Ohne Einschränkung beim Provider kommt jeder mit einem Konto dort hinein.
- **Entzug:** Nimmt man jemandem die Gruppe, kommt er nicht mehr neu herein, eine laufende Session gilt aber bis zu
  ihrem Ablauf (30 Tage ohne Nutzung) weiter. Sofort raus geht es über „Abmelden erzwingen“ unter Admin → Benutzer
  (beendet Sessions und Geräte-Tokens).

**Admin → Benutzer:** Liste der Accounts (Anzeigename, `sub`, Admin, letzter Login). Admin-Recht geben/nehmen,
„Abmelden erzwingen“, Account löschen (löscht auch Bewertungen und Kommentare; seine Rezepte bleiben mit leerem
Ersteller; hat die Person beim Provider noch Zugang, bekommt sie beim nächsten Login einen neuen, leeren Account).
Niemand kann sich selbst löschen oder sich das Admin-Recht nehmen; der letzte Admin kann nicht gelöscht werden.

**Bei jedem Request** wird geprüft, dass Session bzw. Token zu einem existierenden Account gehören, damit Löschen
und „Abmelden erzwingen“ sofort wirken.

**Konto:** Anzeigename und `sub` (zum Weitergeben an einen Admin), verbundene Geräte (abmelden), abmelden. Kein
Profil zum Bearbeiten – Name kommt vom Provider.

**Fehlerseiten beim Login** (aus `OIDCError`): Provider nicht erreichbar (503, geht von allein weg) vs.
Konfiguration passt nicht (500, Grund steht im Log), wie Dirl.

**Sicherheit** wie WatchSwifty: CSRF über Origin-Prüfung gegen `PUBLIC_URL`, Sessions nur als Fingerprint, ID-Token-
Prüfung aus dem Package, Flow-Cookie statt Session-Zeilen für anonyme Starts.

### Rechte
- Alle Accounts: alle Rezepte sehen, anlegen, bearbeiten, importieren; eigene Bewertung/Kommentar.
- Rezept löschen: Ersteller und Admins.
- Admins zusätzlich: Benutzer verwalten (Admin-Recht, Abmelden erzwingen, löschen).

### Seiten
Alle Seiten zuerst fürs Handy gebaut (s. „Mobil“). Skizzen mit deutschen Texten; Englisch entsprechend.

**Rezepte** (Startseite)
```
Handy                              Desktop
┌───────────────────────┐          [ Suche…            ] Neueste ▾  [🎲 Zufällig] [+ Rezept]
│ CookSwifty        ☰   │          ┌────────┐ ┌────────┐ ┌────────┐ ┌────────┐
│ [ Suche…           ]  │          │ [Bild] │ │ [Bild] │ │ [Bild] │ │ [Bild] │
│ Neueste ▾  🎲  [+]    │          │Lasagne │ │ Dal    │ │ Brot   │ │ Pho    │
│ ┌─────────┐┌────────┐ │          │★4,3 (3)│ │★5 (1)  │ │ –      │ │★4 (2)  │
│ │ [Bild]  ││ [Bild] │ │          └────────┘ └────────┘ └────────┘ └────────┘
│ │ Lasagne ││ Dal    │ │
│ │ ★4,3 (3)││ ★5 (1) │ │
│ └─────────┘└────────┘ │
└───────────────────────┘
```
- Raster aus Karten (Bild, Titel, Durchschnitt der Sterne mit Anzahl). Ohne Bild ein neutraler Platzhalter.
  Handy zwei Spalten, breiter mehr.
- Suche über Titel und Zutaten (htmx, beim Tippen, verzögert), ohne Groß-/Kleinschreibung; Suchbegriff und Sortierung
  stehen in der URL.
- Sortierung: Neueste, Titel A–Z, Beste Bewertung.
- **Zufällig (🎲):** öffnet ein zufälliges Rezept. Ist eine Suche aktiv, eines aus den Treffern. Auf der Rezeptseite
  gibt es „Noch eins“ (nächstes zufälliges, nicht dasselbe noch mal, sofern es mehr als eins gibt). Keine Rezepte:
  Button ausgeblendet.
- Leere Sammlung: Hinweis mit den drei Wegen zum Anlegen.

**Rezept**
- Bild, Titel, Beschreibung, Portionen und Zeiten, Quelle als Link.
- Zutaten als Liste, Zubereitung als nummerierte Schritte (Abschnittsüberschriften unnummeriert).
- **Bildschirm anlassen:** Schalter oben auf der Seite (s. „Bildschirm wach halten“).
- Block „Bewertungen“: eigene Sterne und eigener Kommentar direkt bearbeitbar (htmx); darunter die der anderen mit
  Namen und Datum.
- Aktionen: Bearbeiten (alle), Löschen (Ersteller und Admins, mit Bestätigung).

**Rezept anlegen** (eine Seite, drei Wege)
- *Von URL:* URL einfügen → Server lädt die Seite, liest schema.org-Recipe, lädt das Bild → das ausgefüllte
  Bearbeiten-Formular erscheint; gespeichert wird erst auf „Speichern“.
- *Manuell:* leeres Bearbeiten-Formular.
- *Datei importieren:* Datei hochladen (s. „Import“), legt direkt an und zeigt eine Zusammenfassung.

**Bearbeiten:** Titel (Pflicht), Beschreibung, Bild (hochladen – auf dem Handy auch direkt mit der Kamera –,
ersetzen, entfernen), Portionen, Zeiten (Minuten), Quelle, Zutaten (Textfeld, eine Zutat pro Zeile), Zubereitung
(Textfeld, Schritte durch Leerzeile getrennt). In beiden Textfeldern ist eine Zeile, die mit `#` beginnt, eine
Abschnittsüberschrift. Zwei Personen bearbeiten gleichzeitig: wer zuletzt speichert, gewinnt.

**Konto**, **Admin → Benutzer**: s. „Accounts und Zugang“.

### Mobil
- Mobile-first-CSS, keine Layout-Bibliothek nötig. Inhalt nie breiter als der Bildschirm, kein horizontales Scrollen.
- Tap-Flächen mindestens 44 × 44 px, Eingabefelder mit mindestens 16 px Schrift (sonst zoomt iOS beim Fokus).
- Rezeptseite einspaltig, gut lesbare Schrift (Grundgröße ≥ 18 px), Zutaten und Schritte mit großzügigem Abstand.
  Auf breiten Bildschirmen Zutaten links, Schritte rechts.
- Formulare einspaltig, passende Tastaturen (`type="url"`, `inputmode="numeric"`), Bild-Upload mit Kamera-Option
  (s. „Bilder“).
- Navigation: auf dem Handy kompakter Kopf mit Menü; Aktionen am Rezept erreichbar ohne Scrollen nach oben (z. B.
  feste Leiste unten oder oben).
- Hell- und Dunkelmodus nach Systemeinstellung, Safe-Area-Abstände (Notch, Home-Indikator).
- **Web-App-Manifest** und Icons, damit sich CookSwifty auf den Home-Bildschirm legen lässt (Vollbild, eigener Name).
- Abnahme: die Seiten werden in 375 px Breite (iPhone) und 768 px (Tablet) geprüft; ein Test prüft das
  `viewport`-Meta-Tag.

### Bildschirm wach halten
- Schalter „Bildschirm anlassen“ auf der Rezeptseite, über die Screen Wake Lock API des Browsers (kleines
  Inline-Skript).
- Die Wahl wird im Browser gemerkt (`localStorage`); ist sie an, wird die Sperre auf jeder Rezeptseite angefordert
  und nach dem Zurückkehren in den Tab (`visibilitychange`) neu angefordert. Auf anderen Seiten ist sie aus.
- Ohne Unterstützung (älterer Browser, kein HTTPS) wird der Schalter nicht angezeigt. Die Doku nennt die Bedingungen:
  HTTPS (oder `localhost`), iOS Safari ab 16.4, als Home-Bildschirm-App ab iOS 18.4.
- Die API braucht dafür nichts (die App nutzt `isIdleTimerDisabled`).

### Import
Grundlage: Mealie-Quellcode v3.33.0 (`mealie/schema/recipe/*.py`, `mealie/services/exporter/`,
`mealie/routes/recipe/shared_routes.py`, `mealie/services/recipe/mealie_export.py`,
`mealie/services/scraper/cleaner.py`).

**Was hochgeladen werden kann** (eine Datei, Format wird am Inhalt erkannt):

| Datei | Herkunft | Aufbau |
|---|---|---|
| `.json`, ein Rezept | schema.org-Recipe (JSON-LD) oder Mealie-Rezept-JSON (JSON-Editor/API, camelCase, oder aus einem Export, snake_case) | ein Objekt, ein Array oder ein `@graph` |
| `.zip`, ein Rezept | Mealie: Rezeptmenü → Herunterladen | flach: `<slug>.json` + `original.webp` |
| `.zip`, viele Rezepte | Mealie: Datenverwaltung → Rezepte → „Alle exportieren“ | `recipes/<slug>/<slug>.json` + `recipes/<slug>/images/original.webp` (weitere Dateien werden ignoriert) |

Nicht unterstützt: Mealies Admin-Backup (`database.json`), andere Dienste mit eigenem Format. Die Import-Seite sagt,
welche Dateien gehen und wo man sie in Mealie bekommt (Docs-Link).

**Erkennung:** Ein Objekt mit `@type`/`type` „Recipe“ (auch in einem Typ-Array) ist schema.org. Ein Objekt mit
`slug` und `recipeIngredient`/`recipe_ingredient` als Liste von Objekten ist Mealie. Mealie-Felder werden in
camelCase **und** snake_case gelesen.

**Abbildung Mealie → Rezept**
- `name` → Titel; `description` → Beschreibung; `orgURL`/`org_url` → Quelle; `dateAdded`/`createdAt` → angelegt am.
- `notes[]` (`title`, `text`) → an die Beschreibung angehängt, je Notiz ein Absatz „Titel: Text“.
- `recipeIngredient[]`: `display`, sonst `originalText`, sonst aus `quantity`, `unit.name`, `food.name`, `note`
  zusammengesetzt. `title` (Abschnitt) → eigene Überschriftszeile davor.
- `recipeInstructions[]`: `title` → Überschrift davor, `text` → Schritt.
- Zeiten: `prepTimeSeconds`/`performTimeSeconds`/`totalTimeSeconds` → Minuten; fehlen sie (ältere Exporte), wird der
  Freitext (`prepTime`, `performTime`, ältere `cookTime`/`cook_time`, `totalTime`) gelesen („1 hour 30 minutes“,
  „1 Stunde 30 Minuten“, „90 min“, ISO 8601). `performTime` → Kochzeit.
- Portionen: `recipeYield`, sonst `recipeServings` als Zahl.
- Bild: `original.webp` aus dem ZIP (Mealies `image`-Feld ist nur ein Cache-Schlüssel und wird ignoriert).
- `rating` (Durchschnitt aller Mealie-Nutzer, > 0) → auf ganze Sterne gerundet die Bewertung des importierenden
  Accounts.
- `comments[]` (`text`, `user.username`): Gibt es einen Account mit demselben `username` (ohne Groß-/Kleinschreibung),
  wird der Text dessen Kommentar (mehrere Kommentare derselben Person mit Leerzeile verbunden). Sonst verworfen und in
  der Zusammenfassung mit Mealie-Benutzername gezählt.
- Verworfen (Nicht-Ziel): Tags, Kategorien, Werkzeuge, Nährwerte, Einstellungen, Anhänge, Zeitleisten-Bilder.

**Abbildung schema.org → Rezept** (für URL-Import und `.json`)
- Rezeptknoten finden: alle `<script type="application/ld+json">`-Blöcke, darin Objekte, Arrays und `@graph`;
  `@type` als String oder Array. Mehrere Rezepte auf einer Seite: das erste.
- `name`, `description`, `url` (sonst die geladene URL) → Titel, Beschreibung, Quelle.
- `recipeIngredient`: Array von Strings, ein String mit Zeilenumbrüchen oder `{textValue}`-Objekte.
- `recipeInstructions`: String mit Zeilenumbrüchen, Array von Strings, `HowToStep` (`text`, sonst `name`),
  `HowToSection` (`name` → Überschrift, Schritte aus `itemListElement`/`item`), einzelnes Objekt statt Array,
  Objekt mit Index-Schlüsseln. HTML-Tags und Entities werden entfernt.
- `image`: String, Array, `ImageObject` (`url`), Array davon, `@id`-Verweis innerhalb des Graphen; das erste nutzbare
  Bild wird geladen.
- `recipeYield`: String, Zahl oder Array (der längste Text gewinnt, z. B. „4 Portionen“ vor „4“).
- `prepTime`, `cookTime`, `totalTime`: ISO 8601, nackte Zahl (= Minuten), `{minValue}`, Array (erstes).
- `aggregateRating` und Bewertungen der Seite werden nicht übernommen.
- Seiten ohne JSON-LD-Rezept (nur Microdata o. Ä.): Meldung „Auf dieser Seite wurde kein Rezept gefunden“ mit
  Angebot, manuell anzulegen.

**Ablauf und Regeln**
- URL-Import zeigt das Ergebnis erst im Bearbeiten-Formular; gespeichert wird beim Klick auf „Speichern“. Das Bild
  wird vorab geladen und bis zum Speichern (höchstens 1 Stunde) zwischengelagert.
- Datei-Import legt direkt an und zeigt eine Zusammenfassung: angelegt, übersprungen, fehlerhaft, je mit Titel und
  Grund, sowie Hinweise auf nicht übernommene Teile (Zeit nicht lesbar, Bild fehlt, Kommentar ohne passenden
  Account). Ein fehlerhaftes Rezept bricht den Rest nicht ab.
- **Dubletten:** Ein Rezept wird übersprungen, wenn es schon eines mit derselben Quell-URL gibt, oder, ohne URL, mit
  demselben Titel (ohne Groß-/Kleinschreibung). So kann man denselben Export ohne Schaden erneut importieren.
  Beim URL-Import gibt es stattdessen einen Hinweis mit Link auf das vorhandene Rezept; speichern geht trotzdem.
- Grenzen: Upload höchstens 200 MB; ZIP-Einträge werden im Speicher gelesen (nie nach Pfadangaben aus dem ZIP auf
  die Platte geschrieben), entpackt zusammen höchstens 1 GB, einzelne JSON-Datei höchstens 5 MB.
- Ersteller importierter Rezepte ist der importierende Account.
- Der Import läuft synchron im Request (ein Mealie-Export mit einigen hundert Rezepten braucht nur Sekunden, da keine
  Bilder aus dem Netz geladen werden). Die Doku weist darauf hin, dass ein Reverse-Proxy große Uploads erlauben muss
  (z. B. `client_max_body_size`). *(Entscheidung des Umsetzers.)*

### Bilder
- Gespeichert als Datei im Daten-Volume (`images/<uuid>.<ext>`), nicht in der Datenbank.
- Erlaubt: JPEG, PNG, WebP; geprüft an den ersten Bytes, nicht an der Endung; höchstens 10 MB. HEIC nicht: Das
  Upload-Feld nennt `accept="image/jpeg,image/png,image/webp"`, dann liefert iOS Kamerafotos als JPEG.
- Ausgeliefert nur an angemeldete Nutzer (Session oder Token), mit langem Cache (Dateiname ändert sich beim Ersetzen).
- Kein Verkleinern auf dem Server in Version 1; Listen laden Bilder `loading="lazy"`.

### Laden fremder Seiten (URL-Import, Bild-Download)
- Nur `http`/`https`, Timeout 10 s, höchstens 5 MB HTML bzw. 10 MB Bild, höchstens 5 Weiterleitungen.
- Keine Ziele im lokalen Netz: Adressen aus Loopback, privaten, Link-Local- und ähnlichen Bereichen werden
  abgelehnt (nach DNS-Auflösung, auch bei Weiterleitungen), damit ein Account den Server nicht ins Heimnetz
  schicken kann.
- Ein realistischer Browser-`User-Agent`, da manche Rezeptseiten Bots sonst abweisen.

### App-API (`/api/v1`)
Gebaut wie bei WatchSwifty:
- **Spec zuerst:** `Sources/CookSwiftyAPI/openapi.yaml` ist die einzige Quelle; swift-openapi-generator erzeugt zur
  Build-Zeit den Server-Stub (`APIProtocol`) und ein öffentliches Library-Produkt `CookSwiftyClient` (Typen + Client)
  für eine spätere iOS-App. Die Spec wird unter `/api/openapi.yaml` ausgeliefert, `/api` zeigt die API-Doku.
- **Anmeldung der App:** Browser-Login mit PKCE wie WatchSwifty (`APIAuthorizeController`): Die App öffnet
  `/api/authorize` im System-Browser, dort läuft der normale OIDC-Login, danach Bestätigung
  „Gerät verbinden“ und Rückgabe eines Codes, den die App unter `/v1/auth/token` gegen ein Geräte-Token tauscht.
  Danach nur noch `Authorization: Bearer cs_…`; Session-Cookies gelten in der API nicht.
- **Fehler:** `{"code", "message"}`; `code` stabil und englisch, `message` in `APP_LANGUAGE`.
- **Endpunkte** (Gruppen; genaue Pfade und Schemas legt die Spec fest):
  - `version` (Server-Version, API-Version; ohne Anmeldung)
  - `auth/token`, `me` (Account), `me/devices` (auflisten, abmelden)
  - `recipes`: Liste mit Suche, Sortierung und Seitenweise (`cursor`/`limit`), `recipes/random` (optional mit Suche),
    Detail inkl. aller Bewertungen, anlegen, ändern, löschen
  - `recipes/{id}/image`: holen, hochladen/ersetzen (multipart), entfernen
  - `recipes/{id}/rating`: eigene Sterne/eigenen Kommentar setzen oder löschen
  - `import/url`: liefert den Vorschlag (Felder + temporäre Bild-ID) zum Bearbeiten, legt **nicht** an;
    anlegen dann über `recipes` mit der Bild-ID
  - `import/file`: Datei hochladen, Ergebnis wie die Zusammenfassung im Web
  - `admin/users`: wie Admin → Benutzer
- **Offene Werte:** Wachsende String-Enums (z. B. Sortierungen, Fehler-Codes in Antworten) im Client als offene
  Typen, damit ältere Apps neue Werte vertragen (wie `OpenValues.swift` in WatchSwifty).
- Jeder Endpunkt ruft nur Services, die auch das Web nutzt; Tests decken jeden Endpunkt und die Isolation der
  Admin-Endpunkte ab.

### Betrieb, Build und Releases – exakt wie WatchSwifty
- Dockerfile nach WatchSwifty-Vorbild (Build-Stage `swift:6.x-noble`, schlankes Runtime-Image,
  `docker-entrypoint.sh`), ein Volume `/data` für Datenbank, Bilder und Schlüssel.
- Umgebungsvariablen: `DATABASE_PATH`, `DATA_DIR`, `TOKEN_KEY` / `TOKEN_KEY_FILE`, `PUBLIC_URL`, `APP_LANGUAGE`,
  `OIDC_*`, `ADMIN_SUBJECTS`, `LOG_LEVEL`.
- GitHub Actions wie WatchSwifty: PRs führen `swift test` aus (Image-Build-Check nur bei Änderungen an Docker/Package/
  Workflows); **Push auf `main` veröffentlicht** Image nach `ghcr.io/paddxy95/cookswifty` und ein GitHub-Release;
  Push auf `beta` nur `:beta`. `VERSION`, `CHANGELOG.md`, `scripts/next-version.sh`, `scripts/release-notes.sh`
  übernommen.
- Stabile Schnittstellen wie in WatchSwifty `docs/releases.md#compatibility` (Daten-Upgrades, Umgebungsvariablen,
  Volume, Befehle, `/api/v1`).
- README kurz (Features, Schnellstart, Links), Details unter `docs/` (installation, configuration, sso, import,
  app-api, releases, development).

### Repo und Arbeitsweise *(Entscheidung des Umsetzers)*
- Neues Repo `PaddXy95/cookswifty` neben WatchSwifty (`~/Developer/cookswifty`), gleiches Branch-Modell und dieselben
  Regeln (`dev`/`main`, Feature-Branches von `dev`, Merge mit `--no-ff`, Push auf `main` veröffentlicht). Eigene
  `CLAUDE.md` nach WatchSwifty-Vorbild (inkl. Sprachregeln: UI de/en über die Texttabelle, alles andere Englisch;
  Specs und Pläne Deutsch).
- Dieses Design wird beim Anlegen des Repos dorthin kopiert (`docs/superpowers/specs/`), Pläne entstehen dort. In
  WatchSwifty bleibt es als Referenz für die spätere Umstellung auf das Package.
- Reihenfolge: zuerst das Package (mit Tests, erster Tag), dann die App darauf.

## Später (bewusst nicht jetzt)
- Export der Sammlung als schema.org-JSON (ZIP mit Bildern).
- WatchSwifty auf das OIDC-Package umstellen.
- iOS-App auf Basis von `CookSwiftyClient`.
- Vorschaubilder auf dem Server.

## Dem Umsetzer überlassen
- Name des Packages (Arbeitstitel „OIDCKit“).
- Genaue Gestaltung der Seiten im Rahmen der Skizzen und der Regeln unter „Mobil“.
- Ob Durchschnittssterne als Spalte gecacht oder pro Abfrage berechnet werden.
- Form der Texttabelle (Swift-Typ oder String Catalog).

## Nachträge (2026-12-20, nach dem ersten Durchlauf mit dem Nutzer)
- **Bewertung nur für sich:** Jeder sieht nur seine eigenen Sterne (Karte, Kachel, Sortierung „Meine Bewertung“).
  Es gibt keinen Durchschnitt und keine Sterne anderer. Vergeben über fünf große Sterne, die beim Antippen speichern.
- **Kommentare statt eines Kommentars:** Jeder kann beliebig viele Kommentare mit Datum und Uhrzeit schreiben; alle
  sehen alle Kommentare mit Namen. Löschen dürfen Autor und Admins. Bestehende Einzelkommentare werden übernommen.
  (Mealie-Import, Plan 3: Kommentare werden zu Einträgen dieser Liste.)
- **Portionen umrechnen (ersetzt das Nicht-Ziel):** Auf der Rezeptseite − und + an den Portionen; Mengen am
  Zeilenanfang der Zutaten („500 g“, „1,5 kg“, „1/2“, „½“, „2-3“) werden im Browser umgerechnet, nichts wird
  gespeichert. Zeilen ohne Menge bleiben unverändert.
- **„Noch eins“ entfällt** auf der Rezeptseite; der Würfel im Kopf bleibt.
- **Rückmeldung beim Speichern:** „✓ Gespeichert“ bei Sternen und Kommentaren, „Rezept gespeichert.“ nach dem Formular.
- **Logging:** Standard `info` auch im Docker-Image (Vapor nimmt sonst `notice`). `info`: Start, Anmeldungen, neue
  Konten, Rezept angelegt/geändert/gelöscht; `notice`: Admin-Aktionen; `debug`: jede Anfrage, Bewertungen, Kommentare.
- **Gestaltung:** Menü oben, Karten im Stil „B · App“, Formular im Aufbau „C · Kompakt“ (Mockups: Artifact
  „CookSwifty Layout-Vorschläge“, Seite „Auswahl“).
- **Teilen (2026-12-20):** Auf der Rezeptseite „Teilen“. Erzeugt pro Rezept einmal einen Link `/s/<Zufalls-Schlüssel>`
  (nicht die Rezept-ID), den jeder Angemeldete teilen oder mit „Teilen beenden“ ungültig machen kann; Löschen des
  Rezepts beendet ihn auch. Die Seite hinter dem Link ist ohne Anmeldung lesbar: Bild, Titel, Beschreibung, Zeiten,
  Zutaten, Schritte, Quelle, Portionen umrechnen, Bildschirm anlassen – ohne Menü, Sterne, Kommentare, Namen und
  Bearbeiten, mit `noindex`. Die App-API bekommt das Teilen vorerst nicht.
