# CookSwifty

A dead simple, self-hosted recipe collection. Recipes with an image, your own rating and comments – nothing more.

- **One shared collection:** everybody who can sign in sees every recipe.
- **Ratings per person:** your own stars (1–5) on every recipe, plus dated comments everyone can read.
- **Add recipes** by hand, from a web address (schema.org recipe data) or by importing a Mealie export: [Import](docs/import.md).
- **Search, sort and a random recipe** (🎲) when you cannot decide.
- **Share a recipe** with a public read-only link – no account needed to read it, no comments or ratings shown.
- **Made for the kitchen:** mobile-first, light and dark, "keep screen on" while cooking, installable as a home-screen app.
- **Sign-in only through your OIDC provider** (Pocket ID, Authentik, Keycloak, …) – no passwords in CookSwifty.
- German or English interface (`APP_LANGUAGE`).

## Quick start

```bash
curl -O https://raw.githubusercontent.com/PaddXy95/cookswifty/main/docker-compose.yml
curl -o .env https://raw.githubusercontent.com/PaddXy95/cookswifty/main/.env.example
# fill in .env (PUBLIC_URL, OIDC_*, TOKEN_KEY=$(openssl rand -base64 32))
docker compose up -d
```

Register CookSwifty at your provider first: [Single sign-on](docs/sso.md). The first account that signs in becomes
admin.

## Documentation

- [Installation](docs/installation.md)
- [Configuration](docs/configuration.md)
- [Single sign-on](docs/sso.md)
- [Import](docs/import.md)
- [App API](docs/app-api.md)
- [Operations](docs/operations.md) (backup, logs)
- [Releases](docs/releases.md)
- [Development](docs/development.md)

## License

MIT, see [LICENSE](LICENSE).
