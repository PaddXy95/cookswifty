# Changelog

All notable changes to CookSwifty are documented here. Versions follow [Semantic Versioning](https://semver.org).

## [Unreleased]

## [0.1.3] – 2026-12-25

### Changed
- Automatic actions are logged: every import with its start, each recipe (created, skipped or failed, with the reason),
  loaded images and totals, and the daily and hourly cleanups. The start line names the log level.

### Fixed
- An empty or misspelled `LOG_LEVEL` hid everything but "Server started"; it now counts as `info`.

## [0.1.2] – 2026-12-20

### Fixed
- Tapping a star on a phone sets that star (a tap near the fifth star used to give one star).

### Security
- Web-address imports run one at a time per person and four at a time in all, and pending images have a quota, so
  nobody can fill the disk or memory with imports.
- The App API refuses requests without a valid token before reading their body; the token exchange accepts at most
  16 KB; API answers are never cached.
- The device consent page allows the app's address scheme as form target, strips invisible text-direction characters
  from device names and keeps at most five pending sign-in codes per person.
- Shared recipe images are no longer cached by shared proxies; sharing the same recipe twice at once gives one link.

## [0.1.1] – 2026-12-20

### Added
- Share a recipe: **Teilen** creates a public link `/s/…` that anyone can read without signing in – image, times,
  ingredients and steps, without stars, comments or names, not indexed by search engines. **Teilen beenden** (stop
  sharing) ends the link.

## [0.1.0] – 2026-12-20

### Added
- Shared recipe collection with title, description, servings, times, source, ingredients and steps (with section
  headings) and one image per recipe.
- Your own stars (1–5) on every recipe (everyone sees only their own), dated comments everyone can read, and
  servings +/- that scale the ingredient amounts.
- Search in titles and ingredients, sorting by newest, title or rating, and a random recipe.
- Sign-in only through one OIDC provider; the first account (or `ADMIN_SUBJECTS`) is admin. Account page, user
  administration with force sign-out, `check-config`.
- German and English interface (`APP_LANGUAGE`), mobile-first layout in light and dark, installable as a home-screen
  app, "keep screen on" on recipe pages.
- Docker image, Compose file, CI and release workflow.
- Import from a web address: the recipe data of the page (schema.org) fills the new-recipe form, image included;
  nothing is saved until you save. Addresses in the local network are refused.
- Import of Mealie exports (one recipe or all recipes, ZIP or JSON) and schema.org JSON files, with a summary of what
  was created, skipped, failed or not taken over. Mealie ratings become the importer's own stars, comments go to the
  account with the same user name. File imports run in the background with a progress page that may be closed.
- App API at `/api/v1` with device sign-in through the browser (PKCE), recipes, images, stars, comments, import
  and user administration; described in `openapi.yaml`, with the Swift client library `CookSwiftyClient`. Connected
  devices are listed under **Konto** (account), where they can be signed out.
- Loading bar when a page or action takes a moment, images that load with a placeholder, and the recipe image in
  full screen.

### Security
- Import parsing runs in linear time, so crafted pages or files cannot hang the server; ZIP entries, parallel
  uploads and kept import results are limited.
- Fetching recipe pages never reaches the local network (also not through redirects, NAT64 or 6to4 addresses) and
  stops after 20 seconds.
- Imported comments go under other accounts only when an admin imports; source addresses whose shown host could
  differ from where the link goes are refused.
- Sessions end 7 days after sign-in; device tokens and sessions are stored only as hashes.
- Strict Content-Security-Policy, nosniff, Referrer-Policy and no caching of pages; log lines cannot be forged.
