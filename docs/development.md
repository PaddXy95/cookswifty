# Development

Swift 6.3+ on macOS or Linux. No JavaScript build step: htmx is vendored in `Public/js/`.

```bash
swift build
swift test                          # whole suite (Swift Testing)
swift test --filter RecipeServiceTests
```

## Running locally without a provider

The development environment offers a sign-in without OIDC at `/dev/login`, as the subject given in
`DEV_LOGIN_SUBJECT`. It is only registered with `--env development`; the Docker image always runs `production`.

```bash
mkdir -p .dev
DATABASE_PATH=.dev/dev.sqlite DATA_DIR=.dev PUBLIC_URL=http://localhost:8080 \
  OIDC_ISSUER=https://id.example.test OIDC_CLIENT_ID=dev OIDC_CLIENT_SECRET=dev DEV_LOGIN_SUBJECT=dev \
  swift run App serve --env development
```

Then open <http://localhost:8080/dev/login>. `APP_LANGUAGE=en` switches the interface to English.

## Texts

Every visible text lives in `Sources/App/Web/Texts.swift` (declaration) and `Texts+de.swift` / `Texts+en.swift`
(values). Both languages are complete instances of the same struct, so a missing translation does not compile.

[Back to the README](../README.md)
