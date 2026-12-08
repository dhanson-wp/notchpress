# NotchPress sign-in service

NotchPress is open source, so the copies people download can't carry a WordPress.com app secret. This small service holds it and does the one step that needs it: trading a sign-in code for a token.

It has no dependencies and no storage. It never logs or keeps codes, verifiers, or tokens.

| Route | What it does |
|---|---|
| `GET /callback` | WordPress.com sends the browser here after sign-in. The page passes the code to `notchpress://oauth/callback` and says "You can close this tab". |
| `POST /exchange` | NotchPress trades the code for a token. The service checks the PKCE verifier first, so a code caught by another app is useless. |
| `GET /health` | `{"ok": true, "configured": true}` once the client ID and secret are set. |

The full contract is in [docs/wpcom-oauth.md](../../docs/wpcom-oauth.md#broker-contract).

## Settings

| Variable | |
|---|---|
| `WPCOM_CLIENT_ID` | The WordPress.com app's client ID. Not secret. |
| `WPCOM_CLIENT_SECRET` | The app's secret. Set it as a secret on your host, never in a file in this repo. |
| `ALLOWED_REDIRECT_URIS` | Optional, comma-separated. Redirect URLs the service will exchange codes for. Defaults to its own `/callback`. |
| `APP_CALLBACK_URL` | Optional. Where `/callback` sends the code. Defaults to `notchpress://oauth/callback`. |

## Setting it up

1. **Register a WordPress.com app** at <https://developer.wordpress.com/apps/>. Name it NotchPress, and set the redirect URL to `https://<where the service lives>/callback`. If you don't know the address yet, deploy first (step 2), then come back and fill it in.
2. **Deploy.** The service runs as [Spacefast](https://spacefast.com) Worker routes in the `notchpress` Space, next to the NotchPress landing page. `functions/callback.js`, `functions/exchange.js` and `functions/health.js` claim only those three paths; every other path is the Space's static files. The landing page is `index.html` plus the `assets/` folder (icon, screenshots, demo videos). The blog is `blog/` (generated, see below). Publish those with the three `functions/` files and `src/broker.js`, and leave `README.md`, `package.json`, `test/` and `blog-src/` out, since anything published is served.

   ```bash
   zsh tools/publish-site.sh preview      # a preview version, live site untouched
   zsh tools/publish-site.sh production   # live, then checks /health, /callback and the blog
   ```

   The script stages exactly the files above, refuses to publish if any sign-in file is missing, and checks the live routes afterwards. Use it rather than `sf publish` in this folder, which would also publish the files that must stay out.

   Then add two Space Variables in the Space's settings: `WPCOM_CLIENT_ID`, and `WPCOM_CLIENT_SECRET` marked secret. The secret never goes in this repo.

   To try it locally, or on any host that runs Node 18+ behind HTTPS: `node src/node.js` with the variables above, plus `PORT`, and `PUBLIC_ORIGIN` when a proxy sits in front.
3. **Check it:** `curl https://<service>/health` should say `"configured": true`.
4. **Point releases at it.** Fill in `tools/wpcom-public.json` in the repo and commit it. These values are public; the secret is not among them.

   ```json
   {
     "WPCOM_CLIENT_ID": "12345",
     "WPCOM_REDIRECT_URI": "https://<service>/callback",
     "WPCOM_BROKER_URL": "https://<service>"
   }
   ```

   The next `tools/release.sh` builds a NotchPress that signs in through the service. To try it before a release, put the same three values in `Secrets.local.json` (leave `WPCOM_CLIENT_SECRET` empty) and run `./build.sh --open`.

## Blog

Posts live in `blog-src/posts/` as Markdown, named `YYYY-MM-DD-slug.md`, with front matter:

```markdown
---
title: "NotchPress 0.6.0: something new"
date: 2026-12-20
tag: Release        # Release, Feature, or Tip
version: 0.6.0      # optional
summary: One or two sentences for the blog index, the home page, and the feed.
---
Body in Markdown. `{root}` links to the site root, e.g. `{root}assets/status.jpg`.
> **Tip:** a line like this becomes a tip box.
```

Then run `node blog-src/build.mjs` from `services/auth`. It writes `blog/index.html`, `blog/<slug>/index.html` and the Atom feed `blog/feed.xml`, and refreshes the "From the blog" band on the home page with the three newest posts. Commit the output and publish the whole `blog/` folder with the rest. `--preview` makes links point at `index.html` files for viewing without a web server; don't commit or publish that build.

## Tests

```bash
cd services/auth
npm test
```

Node's built-in test runner, no install needed.
