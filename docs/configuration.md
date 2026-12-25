# Configuration

CookSwifty is configured only through environment variables. Missing or invalid required values stop the start with a
message naming the variable.

| Variable | Default | Description |
|---|---|---|
| `PUBLIC_URL` | required | The address in the browser: `https://host[:port]`, no path. The only origin accepted for changes (CSRF protection); the OIDC callback is `<PUBLIC_URL>/auth/callback`. |
| `OIDC_ISSUER` | required | The issuer exactly as the provider's discovery document states it. |
| `OIDC_CLIENT_ID` | required | Client ID at the provider. |
| `OIDC_CLIENT_SECRET` | required* | Secret of the confidential client. |
| `OIDC_CLIENT_SECRET_FILE` | – | *Instead of `OIDC_CLIENT_SECRET`: a file holding the secret (Docker secrets). |
| `OIDC_NAME` | `SSO` | Name of the provider on the sign-in button. |
| `OIDC_SCOPES` | `openid profile email` | Requested scopes, separated by spaces or commas; must contain `openid`. |
| `OIDC_FORCE_REAUTH` | `false` | `true` asks the provider for a fresh sign-in every time (`prompt=login`). |
| `ADMIN_SUBJECTS` | – | Comma-separated provider user IDs (`sub`) that are always admins (emergency access). When set, the first account does not become admin automatically. |
| `APP_LANGUAGE` | `de` | Interface language: `de` or `en`. |
| `TOKEN_KEY` | generated | Server key (32 bytes, Base64: `openssl rand -base64 32`). Without it a key is generated as `token.key` in `DATA_DIR`. |
| `TOKEN_KEY_FILE` | – | Instead of `TOKEN_KEY`: a file holding the key. |
| `DATABASE_PATH` | `/data/cookswifty.sqlite` | SQLite database. |
| `DATA_DIR` | folder of `DATABASE_PATH` | Images (`images/`) and the generated key. |
| `HOST` / `PORT` | `0.0.0.0` / `8080` | Where the server listens (always `127.0.0.1` while the development login is on). |
| `LOG_LEVEL` | `info` | `debug`, `info`, `notice`, `warning`, `error`. `info` logs starts, sign-ins, new accounts, admin actions, recipe changes, every import (start, each recipe with its result, images, totals) and the automatic cleanups; `debug` adds every request, ratings and comments. An empty or unknown value counts as `info`. |
| `DEV_LOGIN_SUBJECT` | – | Development only, see [Development](development.md). Only works with `--env development` and a `PUBLIC_URL` on localhost. |

[Back to the README](../README.md)
