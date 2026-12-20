# Single sign-on (OIDC)

CookSwifty has no passwords: everybody signs in through one OpenID Connect provider.

## Who gets in

**The provider decides.** Everybody the provider lets through gets an account on the first sign-in – there is no
approval step in CookSwifty. So restrict the client at the provider, for example to a group `cookswifty`.
**Without such a restriction, everybody with an account at the provider can use CookSwifty.**

- The **first account** becomes admin, unless `ADMIN_SUBJECTS` is set: then exactly the listed provider user IDs (`sub`)
  are admins on every sign-in, and nobody can take that away in the interface (emergency access).
- Admins can make other accounts admin under **Admin → Benutzer** (users).
- **Taking access away:** remove the user from the group at the provider. A running session ends at the latest 7 days after
  sign-in (or after 30 days without use); for an immediate end use **Abmelden erzwingen** (force sign-out) under
  **Admin → Benutzer**. Within those 7 days people are sent through the provider again, usually without typing anything. Deleting an
  account removes its ratings and comments; its recipes stay. If the provider still lets the person in, they get a new,
  empty account on the next sign-in.
- Everybody sees their own `sub` under **Konto** (account), to pass it on for `ADMIN_SUBJECTS`.

## Registering CookSwifty at the provider

Create a **confidential** client (with secret) using the Authorization Code Flow with PKCE (S256), and the callback URL
`<PUBLIC_URL>/auth/callback`. ID tokens must be signed asymmetrically (RS256, ES256, …), not with HS256. Copy the issuer
exactly from the provider's discovery document (`<issuer>/.well-known/openid-configuration`): a missing or extra trailing
slash makes every sign-in fail.

- **Pocket ID:** create an OIDC client, callback URL as above, under access choose the allowed user group. The issuer
  is the base URL, e.g. `https://id.example.org`.
- **Authentik:** create an OAuth2/OpenID provider with a signing key, and an application with a binding to the allowed
  group. The issuer looks like `https://auth.example.org/application/o/cookswifty/`.
- **Keycloak:** create a confidential OpenID Connect client in your realm; restrict access, e.g. with a client role
  required by an authentication flow. The issuer looks like `https://kc.example.org/realms/home`.

Check the connection: `docker compose run --rm cookswifty check-config` prints the issuer and the number of signing
keys, or the reason why it fails.

## When signing in fails

The sign-in page tells two cases apart:

- **The provider is not reachable** (HTTP 503): goes away by itself once the provider answers again.
- **The sign-in settings do not match the provider** (HTTP 500): needs a change. The server log names the reason, for
  example another issuer in the discovery document or a client secret the provider refuses.

[Back to the README](../README.md)
