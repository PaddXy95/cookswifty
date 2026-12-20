# Installation

CookSwifty runs as one Docker container with one volume (`/data`: database, images, generated key).

1. Register CookSwifty at your sign-in provider: [Single sign-on](sso.md).
2. Download `docker-compose.yml` and `.env.example` (see the [README](../README.md)), save the example as `.env` and fill
   it in. Every variable is described under [Configuration](configuration.md).
3. `docker compose up -d`, then open `PUBLIC_URL` and sign in. The first account becomes admin.

Check the setup without starting the server:

```bash
docker compose run --rm cookswifty check-config
```

## Reverse proxy

Put CookSwifty behind a reverse proxy with HTTPS. `PUBLIC_URL` must be the address users type into the browser; the
proxy has to pass the `Host` header (or `X-Forwarded-Host`). Allow uploads of at least 200 MB (Mealie exports with images
can be large), e.g. for nginx:

```nginx
client_max_body_size 200m;
```

**Keep screen on** (**Bildschirm anlassen**) on recipe pages needs HTTPS (or `localhost`): browsers only offer the Screen
Wake Lock API in a secure context. On iPhone it works in Safari from iOS 16.4 and as a home-screen app from iOS 18.4;
where it is missing, the switch is hidden.

## Updating

```bash
docker compose pull && docker compose up -d
```

Database changes are applied automatically on start. See [Releases](releases.md) for what stays compatible.

[Back to the README](../README.md)
