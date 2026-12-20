# App API

CookSwifty has a JSON API for apps at `/api/v1`. Its single description is
[`openapi.yaml`](../Sources/CookSwiftyAPI/openapi.yaml), also served at `/api/openapi.yaml`; `/api` shows a short page
with the links. Swift apps can use the library `CookSwiftyClient` from this package (generated from the same file).

## Connecting a device

Apps never see a password: the person signs in in a browser window and confirms the device (Authorization Code flow
with PKCE, like OAuth 2.0 for native apps).

1. The app creates a random `code_verifier` (43–128 characters of `A–Z a–z 0–9 - _`) and its challenge
   `BASE64URL(SHA256(code_verifier))`.
2. It opens, in a system browser sheet (`ASWebAuthenticationSession` on iOS):
   `<server>/api/authorize?redirect_uri=dev.patmei.cookswifty:/auth&state=<random>&code_challenge=<challenge>&code_challenge_method=S256&device_name=<name>`
   The person signs in through the provider if needed and sees **Gerät verbinden** (connect device).
3. On **Verbinden** (connect) the browser goes to `dev.patmei.cookswifty:/auth?code=<code>&state=<state>`; on
   **Abbrechen** (cancel) to `…?error=access_denied&state=<state>`. Check that `state` is yours.
4. Within 60 seconds the app exchanges the code, once:
   `POST /api/v1/auth/token` with `{"code": "…", "codeVerifier": "…", "redirectUri": "dev.patmei.cookswifty:/auth"}`.
   The answer holds the device token `cs_…` (shown only now) and the device.
5. Every further request sends `Authorization: Bearer cs_…`. Session cookies never count for the API.

Only the redirect address `dev.patmei.cookswifty:/auth` is accepted. A token stays valid 90 days after its last use.
It ends earlier when the person signs the device out (app: `POST /api/v1/auth/logout`, or **Konto → Verbundene
Geräte**), when an admin uses **Abmelden erzwingen** (force sign-out) or deletes the account. Then every request gets
401 and the app should connect again.

## Errors

Every error is `{"code": "…", "message": "…"}`. `code` is stable English snake_case; `message` is a sentence for people
in the server's language (`APP_LANGUAGE`). Codes: `unauthorized` (401), `forbidden` (403), `not_found` (404),
`invalid_input` (400 or 422, the message says what), `invalid_grant` (400, token exchange), `conflict` (409, e.g. the
last admin), `too_large` (413), `too_many_requests` (429), `unavailable` (503), `internal` (500), and for the web
address import `address_invalid`, `address_not_allowed`, `page_unreachable`, `page_too_large`, `no_recipe_found` (422).

## Recipes

- `GET /api/v1/recipes?q=&sort=newest|title|rating&limit=50` returns a page; pass `nextCursor` as `cursor` for the next
  one (it is missing on the last page). `limit` is 1–100.
- `GET /api/v1/recipes/{id}` has everything the recipe page shows: the own stars (`myStars`; nobody sees other
  people's stars) and everyone's comments, newest first, with `canDelete`.
- Images: `imagePath` is an address on the server (send the token along); it changes when the image is replaced, so it
  can be cached for long. Upload with `PUT /api/v1/recipes/{id}/image` and the file as body
  (`application/octet-stream`, JPEG, PNG or WebP, at most 10 MB).
- Stars: `PUT /api/v1/recipes/{id}/rating` with `{"stars": 4}`, or `{}` to remove them. Comments:
  `POST /api/v1/recipes/{id}/comments`, `DELETE /api/v1/recipes/{id}/comments/{commentID}` (author or admin).
- Deleting a recipe is for its creator and admins (`canDelete`).

## Import

- **Web address:** `POST /api/v1/import/url` with `{"url": "…"}` returns a proposal (`recipe`, `pendingImage`,
  `duplicate`, `notes`) and saves nothing. One such import runs per person at a time (429 `too_many_requests`
  otherwise). Let the person check it, then send it to `POST /api/v1/recipes`, with the
  `pendingImage` as `pendingImage` (within an hour).
- **File:** `POST /api/v1/import/file?filename=export.zip` with the file as body (at most 200 MB) answers 202 with a job;
  poll `GET /api/v1/import/jobs/{id}` until `status` is `finished` (with `summary`) or `failed` (with `message`). One
  import per person runs at a time (429 otherwise). See [Import](import.md) for what is taken over.

## Admin

`/api/v1/admin/users…` lists accounts, grants or revokes admin rights, signs accounts out and deletes them, with the
same rules as **Admin → Benutzer** (users). Other accounts get 403.

## Compatibility

`/api/v1` only grows: new operations, new optional fields and new values of `ImportJobStatus` and `ImportNoteKind`.
`CookSwiftyClient` decodes unknown values of these two as open types (`isKnown == false`), so older apps keep working.
Anything that would break an app goes to `/api/v2`.
