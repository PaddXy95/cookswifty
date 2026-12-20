# Releases

CookSwifty follows [SemVer](https://semver.org); changes are listed in the [CHANGELOG](../CHANGELOG.md). The running
version is shown at `http://<server>:8080/version`.

## Compatibility

From 1.0.0 on, the interfaces below are stable. A change that breaks one of them only comes with a new major version
(2.0.0) and is listed in its CHANGELOG section under `### Breaking changes` with what to do. Minor versions (1.1.0)
add features and stay compatible, patch versions (1.0.1) fix bugs.

### Data and updates

- An update from any earlier release, 0.1.0 included, needs no manual steps: database changes run automatically on
  start, and versions in between can be skipped.
- There is no downgrade. Database changes cannot be undone; to go back, restore the backup taken before the update
  (see [Operations](operations.md#backup)).
- The sealed sign-in cookie depends on the server key (`TOKEN_KEY`, `TOKEN_KEY_FILE` or `/data/token.key`); a new key
  only ends sign-ins that are in progress.

### Installation and operation

Stable:

- the [environment variables](configuration.md): names, meaning and defaults
- the volume `/data` with `cookswifty.sqlite`, `images/` and `token.key`, port `8080`
- the image `ghcr.io/paddxy95/cookswifty` and its [tags](#image-tags)
- the command `check-config`
- `/healthz` and `/version`
- the [App API](app-api.md) `/api/v1` and the `CookSwiftyClient` library: they only grow; breaking changes go to
  `/api/v2`

A renamed environment variable or command keeps working under its old name, with a warning in the log, until the next
major version.

Not stable: the web UI (pages, addresses, texts), log messages, the database schema itself (read or change it only
through CookSwifty) and `beta` images.

## Image tags

| Tag | Content |
|---|---|
| `latest` | newest release |
| `0.1.3` | exactly this version |
| `0.1` | newest 0.1.x version |
| `beta` | newest beta build (untested, only for a test instance) |
| `beta-abc1234` | beta build of exactly this commit |

For planned updates pin a version, for example `COOKSWIFTY_VERSION=0.1.3` in `.env` with the Compose file from this
repository.

## How releases are built

GitHub Actions:

- Pull request: tests. A trial build of the image (nothing is uploaded) runs only when the pull request changes the
  Docker build: `Dockerfile`, `.dockerignore`, `scripts/docker-entrypoint.sh`, `Package.swift`, `Package.resolved` or
  the workflows.
- Push to `main`: tests and image build run in parallel; only if the tests pass, the image is pushed to GHCR and a
  GitHub release `vX.Y.Z` is created.
- Push to `beta`, or "Run workflow" (GitHub → Actions → CI/CD) on any branch: like `main`, but only the `beta` image
  is pushed and no release is created, see [Testing a beta](#testing-a-beta).

The dependencies are compiled in their own layer of the Docker build and kept in the GitHub Actions cache; as long as
`Package.swift` and `Package.resolved` do not change, a push only rebuilds the app itself.

**Version number:** `VERSION` holds the intended version (start: `0.1.0`). If there is no release for it yet, exactly
this version is published; every further push to `main` increases the last digit (`0.1.1`, `0.1.2`, …). For a new
minor or major version, change `VERSION`, for example to `0.2.0`. If the CHANGELOG has a section `## [X.Y.Z]`, it is
used as the release text; otherwise GitHub generates the list of changes.

On the very first release GitHub creates the package `cookswifty` as private. So that servers can pull it without
signing in, set its visibility to "Public" under GitHub → Packages → cookswifty → Package settings (or run
`docker login ghcr.io` with a token on the server).

## Testing a beta

A push to the `beta` branch builds `ghcr.io/paddxy95/cookswifty:beta` (plus `beta-<commit>`) once the tests pass; any
other branch can be built with GitHub → Actions → CI/CD → "Run workflow". No release is created and `latest` stays
unchanged.

Give the beta its own folder, its own volume and its own address (a separate client at the provider, or a second
callback URL `<beta address>/auth/callback`). Do **not** reuse the normal `docker-compose.yml` with
`COOKSWIFTY_VERSION=beta`: container and volume names are fixed there, so the beta would change your real data, and
database changes of a beta cannot be undone.

```yaml
services:
  cookswifty-beta:
    image: ghcr.io/paddxy95/cookswifty:beta
    container_name: cookswifty-beta
    restart: unless-stopped
    ports:
      - "8081:8080"
    environment:
      PUBLIC_URL: ${PUBLIC_URL:?PUBLIC_URL is missing in .env}
      OIDC_ISSUER: ${OIDC_ISSUER:?OIDC_ISSUER is missing in .env}
      OIDC_CLIENT_ID: ${OIDC_CLIENT_ID:?OIDC_CLIENT_ID is missing in .env}
      OIDC_CLIENT_SECRET: ${OIDC_CLIENT_SECRET:?OIDC_CLIENT_SECRET is missing in .env}
      TOKEN_KEY: ${TOKEN_KEY:?TOKEN_KEY is missing in .env (openssl rand -base64 32)}
    volumes:
      - cookswifty-beta-data:/data

volumes:
  cookswifty-beta-data:
    name: cookswifty-beta-data
```

**Testing with a copy of the real data:** stop both containers and copy the volume:

```bash
docker run --rm -v cookswifty-data:/from:ro -v cookswifty-beta-data:/to ubuntu:noble cp -a /from/. /to/
```

Browsers do not separate cookies by port: if both instances run under the same host name, signing in to the beta
signs you out of the normal instance. Reach the beta under a different name instead.

[Back to the README](../README.md)
