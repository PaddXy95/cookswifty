# CLAUDE.md

CookSwifty is a dead simple, self-hosted recipe collection: Swift 6.3+, Vapor 4, Fluent/SQLite, server-rendered HTML
with Elementary + htmx (no JS build step). Sign-in only through one OIDC provider, via the package `OIDCKit`
(`PaddXy95/OIDCKit`). One shared collection; every account rates and comments per recipe.
Design: `docs/superpowers/specs/2026-12-20-recipe-app-design.md` (German); plans in `docs/superpowers/plans/`.

**Languages:** everything a user sees comes from `Texts` (`Sources/App/Web/Texts*.swift`), with one complete instance
for German and one for English; the instance language is `APP_LANGUAGE` (`de` default, `en`). Never put visible text
directly into pages. README, `docs/*.md`, CHANGELOG, code, comments, logs and config errors are English; specs and plans
under `docs/superpowers/` stay German. Commit messages are English Conventional Commits.

**Anti-goal:** the app must not grow into another Mealie. Every new feature has to justify itself against "dead simple".

## Commands

```bash
swift build
swift test
swift test --filter RecipeServiceTests
DATABASE_PATH=./.dev/dev.sqlite DATA_DIR=./.dev PUBLIC_URL=http://localhost:8080 OIDC_ISSUER=https://id.example.com \
  OIDC_CLIENT_ID=cookswifty OIDC_CLIENT_SECRET=secret swift run App serve
swift run App check-config
docker build -t cookswifty .
```

For a local preview without a provider: `swift run App serve --env development` with `DEV_LOGIN_SUBJECT=dev`, then
open `/dev/login` (only registered in the development environment).

`App` and the tests enable `ExistentialAny`, `InternalImportsByDefault`, `MemberImportVisibility` (import every module
whose members a file uses), `InferIsolatedConformances` and `ImmutableWeakCaptures`.

## Architecture

- `entrypoint.swift` builds `AppConfig` from the environment (`Config/AppConfig.swift`) and calls `configure(...)`.
  Tests call the same `configure` with a `FakeOIDCProvider`.
- `configure.swift` holds the middleware order and the explicit, ordered migration list (append new ones at the end).
- Services hold all rules (`AccountService`, `RecipeService`, `RatingService`, `ImageStore`); web controllers and the
  later App API only call them. Services are reached per request through `Request` extensions (`req.recipes`, …).
- Web: `*Controller.swift` registers routes; pages in `Web/Pages`, fragments in `Web/Components`, shell in
  `Web/Layout.swift`. htmx requests get fragments; errors are swapped into `#flash`.
- Security: Fluent-free hashed sessions (`Auth/WebSession.swift`, cookie `cookswifty_session`), CSRF via
  `OriginCheckMiddleware` against `PUBLIC_URL`, images only for signed-in users.

## Tests

- Swift Testing (`@Suite`, `@Test`, `#expect`), not XCTest.
- `withTestApp { app in … }` (`Tests/AppTests/Support/TestApp.swift`) runs the real `configure` with in-memory SQLite,
  `AppConfig.testing` and a `FakeOIDCProvider`.

## Git workflow

- Changes are made only on `dev` or on a branch off `dev`, never on `main`.
- Every task gets its own branch from an up-to-date `dev`: `git switch dev && git pull && git switch -c feature/<short-description>`.
- A task is done when all tests are green and the user has confirmed the result; then
  `git switch dev && git merge --no-ff feature/<short-description>`.
- On merge conflicts run `git merge --abort` and ask the user.
- Delete branches only after a successful merge (`git branch -d`, never `-D`).

## Releases and CI

Same as WatchSwifty: PRs run `swift test`; a push to `main` publishes `ghcr.io/paddxy95/cookswifty` and a GitHub
release (`VERSION` + matching `## [X.Y.Z]` section of `CHANGELOG.md`); a push to `beta` publishes `:beta` only.
