# Signing in to WordPress.com and self-hosted WordPress

NotchPress signs in two ways. WordPress.com and Jetpack-connected sites use WordPress.com OAuth2. Any other WordPress 5.6+ site uses an Application Password. All of it lives in the `NPAuth` target.

Secrets (OAuth tokens, Application Passwords, AI API keys) are stored only in the Keychain, as generic password items under the service `com.derekhanson.notchpress`. They're readable after first unlock and never sync through iCloud Keychain. Nothing in `NPAuth` logs or puts a secret in an error message.

## WordPress.com OAuth2

NotchPress uses the authorization-code flow with `scope=global`, so one sign-in covers every site on the account, including Jetpack-connected ones.

### Your own WordPress.com app

NotchPress is open source, so the app secret isn't in the repository. If you build from source, register your own app at <https://developer.wordpress.com/apps/> and give the build these Info.plist keys (usually through build settings, so nothing secret is committed):

| Key | What it is |
|---|---|
| `NPWPComClientID` | The app's client ID. |
| `NPWPComClientSecret` | The app's client secret. Leave empty to use a broker instead. |
| `NPWPComRedirectURI` | Exactly the redirect URL registered for the app. |
| `NPWPComBrokerURL` | Optional. A broker that holds the secret (see below). |

Empty values and unreplaced placeholders such as `$(NP_WPCOM_CLIENT_SECRET)` or `__CLIENT_SECRET__` count as missing. `WPComOAuthConfig.load()` returns nil without a client ID and redirect URL, and `isUsable` is false without either a secret or a broker.

A client secret shipped inside a desktop app can be pulled out of the binary. That's acceptable for a build you make for yourself. For a build you hand to other people, use a broker.

### Redirect URLs

WordPress.com requires the `redirect_uri` sent at sign-in to match the registered one exactly. NotchPress supports two forms.

- **Custom scheme:** `notchpress://oauth/callback`. The app's URL handler receives it and calls `WPComOAuth.parseCallback(_:expectedState:)`.
- **Loopback:** `http://127.0.0.1:<port>/callback`. The app starts a `LoopbackCallbackServer` on that port (`WPComOAuth.makeLoopbackServer()`), opens the browser, and awaits `waitForCallback()`. The server listens on 127.0.0.1 only, answers one request with a short "You can go back to NotchPress" page, and times out after five minutes by default. Because the match is exact, register the port you'll use; a random port won't work.

What we could and couldn't confirm (December 2026):

- Confirmed: the redirect must match the registered one exactly, even a trailing slash matters. ([OAuth2 docs](https://developer.wordpress.com/docs/oauth2/))
- Not documented: whether the app registration form accepts custom schemes or `127.0.0.1`/`localhost` redirects. An older oauth-dropins note says WordPress.com rejected redirect URLs containing "localhost"; a later version of that page dropped the warning, and Automattic's own [wp-api-console](https://github.com/Automattic/wp-api-console) README tells developers to register `http://localhost:3000`. Try the custom scheme first; if the form refuses it, use the loopback form.
- Confirmed: WordPress.com's OAuth2 endpoints don't support PKCE, and there's no refresh grant. The docs say implicit-flow tokens expire after two weeks; authorization-code tokens carry no stated expiry, so NotchPress treats a 401/403 from the API as "sign in again".

### Exchange modes

`WPComOAuth.exchange(code:state:)` picks one:

1. **Direct**, when the build has a client secret: `POST https://public-api.wordpress.com/oauth2/token` with form fields `client_id`, `client_secret`, `redirect_uri`, `code`, and `grant_type=authorization_code`. The response's `access_token` is the token.
2. **Broker**, when there's no secret but `NPWPComBrokerURL` is set. The broker holds the secret and does the direct exchange for the app.

### Broker contract

Each `WPComOAuth` instance makes a PKCE-style pair (RFC 7636, S256). `makeState()` returns `<random nonce>.<challenge>`, and that state goes to WordPress.com with the authorize request. WordPress.com hands the state back unchanged with the code. Since WordPress.com doesn't check PKCE itself, the broker does: only the app that started sign-in knows the verifier, so a code intercepted by another app on the same scheme is useless to it.

**Request**

```
POST {brokerURL}/exchange
Content-Type: application/json

{
  "code": "<authorization code>",
  "redirect_uri": "notchpress://oauth/callback",
  "verifier": "<PKCE verifier>",
  "state": "<nonce>.<challenge>"
}
```

**What the broker does**

1. Checks `redirect_uri` is one it serves.
2. Takes the part of `state` after the last `.`, and checks it equals `base64url(sha256(verifier))` without padding. If not, it returns 400 `{"error": "invalid_verifier"}`.
3. Posts to `https://public-api.wordpress.com/oauth2/token` with its `client_id` and `client_secret` plus the `code` and `redirect_uri`, and `grant_type=authorization_code`.
4. Returns WordPress.com's answer, trimmed to what the app needs. It must not log the code or the token.

**Response**

```
200 OK
{ "access_token": "<token>", "blog_id": "<id or 0>", "scope": "global" }
```

On failure, any non-2xx status with `{"error": "<code>"}`. The app shows `access_denied` as "sign-in was cancelled" and anything else as a failed sign-in with the code in parentheses.

Serve a broker over HTTPS only.

### The NotchPress sign-in service

The broker the downloadable builds use lives in the [notchpress-site](https://github.com/dhanson-wp/notchpress-site) repo, next to the website it shares a Space with. It's a single dependency-free file written against the web-standard `Request`/`Response` API, so it runs as Spacefast Worker routes (`functions/`), or on Deno, Bun, or Node 18+. Its README covers setup and deploying.

Besides `POST /exchange`, it serves `GET /callback`, which is what downloadable builds register as their redirect URL:

1. WordPress.com sends the browser to `https://<service>/callback?code=…&state=…`.
2. The page passes `code` and `state` (or `error`) on to `notchpress://oauth/callback`, which brings NotchPress forward, then tells the person they can close the tab. An "Open NotchPress" button covers browsers that ask first or block the automatic hand-off.
3. NotchPress checks the state and calls `/exchange` with `redirect_uri` set to that same `https://<service>/callback`.

An `https` redirect also sidesteps the open question of whether the WordPress.com app form accepts a custom scheme. Nothing in the app changes for it: any redirect that isn't loopback waits for `notchpress://oauth/callback`.

Release builds get the service's public values (client ID, redirect URL, service URL) from `tools/wpcom-public.json`. The client secret lives only in the service.

### After sign-in

`WPComAccount(token:)` reads `GET /rest/v1.1/me` (id, username, display name, avatar) and `GET /rest/v1.2/me/sites`. Sites are kept when `capabilities.edit_posts` is true and dropped when they're deleted, expired, a redirect, or domain-only. Each becomes a `Site` with `kind: .wpcom`, the blog ID, and `accountID` set to the WordPress.com user ID, so the one token is stored once under `wpcom:<user id>`. Capabilities are left at defaults; `NPWordPress` fills them in.

Unverified: the `/me/sites` docs list query parameters but not per-site response fields. `is_deleted`, `is_expired`, and `options.is_domain_only`/`options.is_redirect` are read when present and ignored when not. ([me/sites docs](https://developer.wordpress.com/docs/api/1.2/get/me/sites/))

## Application Passwords (self-hosted WordPress 5.6+)

### Finding the site

`ApplicationPasswordFlow.discover(_:)` accepts what a person would type: `example.com`, `https://example.com/blog/`, even a `wp-admin` or `wp-login.php` link. It defaults to https, follows redirects, and finds the REST root from the `Link: <…>; rel="https://api.w.org/"` header, falling back to `/wp-json/` and then `/?rest_route=/` for sites without pretty permalinks. It then reads `name`, `home`, and `authentication["application-passwords"].endpoints.authorization` from the REST index.

Friendly errors cover: not WordPress, REST API off or blocked, Application Passwords unavailable (no HTTPS, or turned off), and can't reach.

### Approving in the browser

`authorizationURL(for:state:)` opens the site's `authorize-application.php` with:

- `app_name=NotchPress`
- `app_id=9669b12a-0e8d-4dfd-98cc-9fb8f0e2d0cc` (fixed for every install)
- `success_url=notchpress://auth/app-password?state=…`
- `reject_url=notchpress://auth/app-password?state=…&rejected=1`

On approval WordPress appends `site_url`, `user_login`, and `password` to the success URL. If a reject URL is missing it sends the person to the success URL with `success=false`; NotchPress treats either as "cancelled".

What the WordPress docs and code say:

- Confirmed: `success_url` and `reject_url` can't be plain `http://`, but other protocols are fine, including a custom scheme that opens a native app. ([Integration guide](https://make.wordpress.org/core/2020/11/05/application-passwords-integration-guide/))
- Confirmed: since WordPress 6.2, plain `http://` callback URLs are allowed when the site's environment type is exactly `local` (not `development`). A request to also allow localhost regardless of environment ([#57809](https://core.trac.wordpress.org/ticket/57809)) doesn't appear to have landed. ([changeset 55283](https://core.trac.wordpress.org/changeset/55283/trunk/src/wp-admin/includes/user.php), [function reference](https://developer.wordpress.org/reference/functions/wp_is_authorize_application_password_request_valid/))
- Confirmed: Application Passwords are on by default only for sites served over HTTPS. The REST index's `authentication` key is empty when the feature is off, or when the request isn't over HTTPS. Sites and plugins can turn it off with the `wp_is_application_passwords_available` filter.

### Checking the password

`verify(apiRoot:username:password:)` calls `GET wp/v2/users/me?context=edit` with Basic auth. It accepts passwords with or without the spaces WordPress shows. It's also what the paste-a-password fallback uses.

It refuses to send credentials over plain http unless the host is `localhost`, `127.0.0.1`, `::1`, or ends in `.local`, `.test`, or `.localhost`. It also refuses redirects that change host or drop from https to http, so the password never follows a redirect somewhere else. A `401` with `rest_not_logged_in` means the server stripped the Authorization header before WordPress saw it (common on some Apache/CGI setups), and NotchPress says so.
