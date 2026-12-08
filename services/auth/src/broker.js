// NotchPress sign-in service: the WordPress.com OAuth broker.
//
// NotchPress is open source, so downloadable builds can't carry the WordPress.com app secret.
// This service holds it. It does two things:
//
//   GET  /callback   WordPress.com sends the browser here after sign-in. The page hands the code
//                    to the app (notchpress://oauth/callback?code=…&state=…) and says
//                    "You can close this tab".
//   POST /exchange   The app trades the code for a token. The service checks the PKCE verifier
//                    against the challenge carried in `state`, then does the token exchange with
//                    its secret. Contract: docs/wpcom-oauth.md.
//
// It's written against the web-standard Request/Response API with no dependencies, so the same
// file runs as a Spacefast Worker (functions/), or on Deno, Bun, or Node 18+ (src/node.js).
//
// It never logs or stores codes, verifiers or tokens.

export const TOKEN_ENDPOINT = "https://public-api.wordpress.com/oauth2/token";
export const DEFAULT_APP_CALLBACK = "notchpress://oauth/callback";

const MAX_BODY_BYTES = 8 * 1024;
// RFC 7636: a verifier is 43–128 characters from the unreserved set. NotchPress sends 43.
const VERIFIER = /^[A-Za-z0-9\-._~]{43,128}$/;
// A base64url SHA-256 is always 43 characters.
const CHALLENGE = /^[A-Za-z0-9_-]{43}$/;
// What WordPress.com puts in a callback. Codes and states are short and URL-safe.
const CALLBACK_VALUE = /^[A-Za-z0-9\-._~]{1,512}$/;
const ERROR_CODE = /^[a-z0-9_]{1,64}$/;

/**
 * Reads the configuration from an environment object (a Worker's `env`, `process.env`, `Deno.env.toObject()`).
 *
 * WPCOM_CLIENT_ID       The WordPress.com app's client ID. Required.
 * WPCOM_CLIENT_SECRET   The app's secret. Required. Set it as a secret, never in a config file.
 * ALLOWED_REDIRECT_URIS Optional, comma-separated. The redirect URLs the app may exchange codes for.
 *                       Defaults to this service's own /callback.
 * APP_CALLBACK_URL      Optional. Where /callback hands the code. Default notchpress://oauth/callback.
 */
export function readConfig(env = {}) {
  const get = (k) => (typeof env[k] === "string" ? env[k].trim() : "");
  const allowed = get("ALLOWED_REDIRECT_URIS")
    .split(",")
    .map((s) => s.trim())
    .filter(Boolean);
  return {
    clientID: get("WPCOM_CLIENT_ID"),
    clientSecret: get("WPCOM_CLIENT_SECRET"),
    allowedRedirectURIs: allowed,
    appCallbackURL: get("APP_CALLBACK_URL") || DEFAULT_APP_CALLBACK,
  };
}

/** base64url(sha256(verifier)) without padding, as RFC 7636 S256 and NotchPress's PKCEPair. */
export async function challengeFor(verifier) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(verifier));
  let bin = "";
  for (const b of new Uint8Array(digest)) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

/** Compares without short-circuiting, so timing doesn't hint at how much matched. */
export function constantTimeEqual(a, b) {
  if (typeof a !== "string" || typeof b !== "string" || a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

/**
 * Makes the request handler.
 *
 * @param {object} env     See readConfig.
 * @param {object} [deps]  `fetch` for the token call (tests pass a stub).
 * @returns {(request: Request) => Promise<Response>}
 */
export function createBroker(env, deps = {}) {
  const config = readConfig(env);
  const fetchImpl = deps.fetch ?? ((...args) => fetch(...args));

  return async function handle(request) {
    const url = new URL(request.url);
    const path = url.pathname.replace(/\/+$/, "") || "/";
    try {
      if (path === "/exchange") {
        if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: { Allow: "POST" } });
        if (request.method !== "POST") return json(405, { error: "method_not_allowed" }, { Allow: "POST" });
        return await exchange(request, url, config, fetchImpl);
      }
      if (path === "/callback") {
        if (request.method !== "GET" && request.method !== "HEAD") return text(405, "Method not allowed", { Allow: "GET" });
        return callbackPage(url, config);
      }
      if (path === "/health") {
        return json(200, { ok: true, configured: Boolean(config.clientID && config.clientSecret) });
      }
      if (path === "/") return landingPage();
      return text(404, "Not found");
    } catch {
      // No details: an exception message could carry a request value.
      return json(500, { error: "server_error" });
    }
  };
}

async function exchange(request, url, config, fetchImpl) {
  if (!config.clientID || !config.clientSecret) return json(503, { error: "not_configured" });

  const type = (request.headers.get("content-type") || "").toLowerCase();
  if (!type.startsWith("application/json")) return json(415, { error: "unsupported_media_type" });
  const declared = Number(request.headers.get("content-length") || 0);
  if (declared > MAX_BODY_BYTES) return json(413, { error: "request_too_large" });
  const raw = await request.text();
  if (raw.length > MAX_BODY_BYTES) return json(413, { error: "request_too_large" });

  let body;
  try {
    body = JSON.parse(raw);
  } catch {
    return json(400, { error: "invalid_request" });
  }
  if (!body || typeof body !== "object") return json(400, { error: "invalid_request" });
  const { code, redirect_uri: redirectURI, verifier, state } = body;
  if (typeof code !== "string" || !CALLBACK_VALUE.test(code)) return json(400, { error: "invalid_request" });
  if (typeof redirectURI !== "string" || typeof state !== "string" || typeof verifier !== "string") {
    return json(400, { error: "invalid_request" });
  }

  // 1. A redirect this service serves.
  const allowed = config.allowedRedirectURIs.length ? config.allowedRedirectURIs : [`${url.origin}/callback`];
  if (!allowed.includes(redirectURI)) return json(400, { error: "invalid_redirect_uri" });

  // 2. The verifier matches the challenge after the last "." in state.
  const challenge = state.slice(state.lastIndexOf(".") + 1);
  if (!state.includes(".") || !CHALLENGE.test(challenge) || !VERIFIER.test(verifier)) {
    return json(400, { error: "invalid_verifier" });
  }
  if (!constantTimeEqual(await challengeFor(verifier), challenge)) return json(400, { error: "invalid_verifier" });

  // 3. The exchange, with the secret.
  const form = new URLSearchParams({
    client_id: config.clientID,
    client_secret: config.clientSecret,
    redirect_uri: redirectURI,
    code,
    grant_type: "authorization_code",
  });
  let upstream;
  try {
    upstream = await fetchImpl(TOKEN_ENDPOINT, {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded", Accept: "application/json" },
      body: form.toString(),
    });
  } catch {
    return json(502, { error: "upstream_unreachable" });
  }
  let answer = null;
  try {
    answer = await upstream.json();
  } catch {
    answer = null;
  }

  // 4. Only what the app needs.
  if (upstream.ok && answer && typeof answer.access_token === "string" && answer.access_token) {
    return json(200, {
      access_token: answer.access_token,
      blog_id: String(answer.blog_id ?? 0),
      scope: typeof answer.scope === "string" ? answer.scope : "global",
    });
  }
  const code_ = answer && typeof answer.error === "string" && ERROR_CODE.test(answer.error) ? answer.error : "upstream_error";
  // WordPress.com answers 400 for a bad or reused code; pass client errors through, call the rest a bad gateway.
  const status = upstream.status >= 400 && upstream.status < 500 ? 400 : 502;
  return json(status, { error: code_ });
}

function callbackPage(url, config) {
  const q = url.searchParams;
  const forward = new URL(config.appCallbackURL);
  let outcome = "signed_in";
  const error = q.get("error");
  if (error) {
    outcome = error === "access_denied" ? "cancelled" : "failed";
    forward.searchParams.set("error", ERROR_CODE.test(error) ? error : "invalid_request");
  } else {
    const code = q.get("code");
    if (!code || !CALLBACK_VALUE.test(code)) return page(400, "missing", null);
    forward.searchParams.set("code", code);
  }
  const state = q.get("state");
  if (state && CALLBACK_VALUE.test(state)) forward.searchParams.set("state", state);
  return page(200, outcome, forward.toString());
}

// MARK: Responses

const SECURITY_HEADERS = {
  "Cache-Control": "no-store",
  "Referrer-Policy": "no-referrer",
  "X-Content-Type-Options": "nosniff",
  "X-Frame-Options": "DENY",
};

function json(status, value, extra = {}) {
  return new Response(JSON.stringify(value), {
    status,
    headers: { ...SECURITY_HEADERS, "Content-Type": "application/json; charset=utf-8", ...extra },
  });
}

function text(status, value, extra = {}) {
  return new Response(value, { status, headers: { ...SECURITY_HEADERS, "Content-Type": "text/plain; charset=utf-8", ...extra } });
}

const COPY = {
  signed_in: {
    title: "You're signed in",
    body: "NotchPress is finishing up. You can close this tab.",
  },
  cancelled: {
    title: "Sign-in cancelled",
    body: "Nothing was connected. You can close this tab.",
  },
  failed: {
    title: "Sign-in didn't finish",
    body: "WordPress.com didn't approve the sign-in. You can close this tab and try again from NotchPress.",
  },
  missing: {
    title: "Nothing to finish here",
    body: "This page is where WordPress.com sends you after signing in to NotchPress. Start from the app.",
  },
};

const ICON = `<svg viewBox="0 0 108 108" width="64" height="64" aria-hidden="true"><defs><linearGradient id="g" x1="0.33" y1="0" x2="0.67" y2="1"><stop offset="0" stop-color="#4B6BFF"/><stop offset="1" stop-color="#2F49C9"/></linearGradient></defs><rect width="108" height="108" rx="26" fill="url(#g)"/><path d="M27 0h54v11a9 9 0 0 1-9 9H36a9 9 0 0 1-9-9z" fill="#000"/><rect x="24" y="46" width="60" height="7" rx="3.5" fill="#fff" fill-opacity=".95"/><rect x="24" y="62" width="40" height="7" rx="3.5" fill="#fff" fill-opacity=".6"/></svg>`;

function nonce() {
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin);
}

function escapeHTML(s) {
  return s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
}

function page(status, outcome, appURL) {
  const copy = COPY[outcome];
  const n = nonce();
  const button = appURL
    ? `<p><a id="open" class="button" href="${escapeHTML(appURL)}">Open NotchPress</a></p>
       <p class="hint">If NotchPress didn't come forward, use the button.</p>`
    : "";
  // Hands the code to the app once, then wipes it from the address bar and history.
  const script = appURL
    ? `<script nonce="${n}">
        history.replaceState(null, "", location.pathname);
        window.location.href = document.getElementById("open").href;
      </script>`
    : "";
  const html = `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<title>${escapeHTML(copy.title)} · NotchPress</title>
<style nonce="${n}">
  :root { color-scheme: light dark; --bg: #f5f5f7; --fg: #1d1d1f; --muted: #6e6e73; --card: #fff; --accent: #3D5BF0; }
  @media (prefers-color-scheme: dark) { :root { --bg: #0b0b0d; --fg: #f5f5f7; --muted: #a1a1a6; --card: #1c1c1e; --accent: #6E86FF; } }
  * { box-sizing: border-box; }
  body { margin: 0; min-height: 100vh; display: grid; place-items: center; background: var(--bg); color: var(--fg);
         font: 15px/1.5 -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif; }
  main { width: min(420px, calc(100vw - 48px)); padding: 40px 32px 32px; text-align: center; background: var(--card);
         border-radius: 20px; box-shadow: 0 1px 2px rgba(0,0,0,.06), 0 12px 40px rgba(0,0,0,.08); }
  svg { display: block; margin: 0 auto 20px; }
  h1 { margin: 0 0 8px; font-size: 22px; font-weight: 600; letter-spacing: -0.01em; }
  p { margin: 0 0 16px; color: var(--muted); }
  .button { display: inline-block; padding: 9px 18px; border-radius: 999px; background: var(--accent); color: #fff;
            text-decoration: none; font-weight: 500; }
  .button:focus-visible { outline: 3px solid color-mix(in srgb, var(--accent) 40%, transparent); outline-offset: 2px; }
  .hint { font-size: 13px; margin: 0; }
</style>
</head>
<body>
<main>
  ${ICON}
  <h1>${escapeHTML(copy.title)}</h1>
  <p>${escapeHTML(copy.body)}</p>
  ${button}
</main>
${script}
</body>
</html>`;
  return new Response(html, {
    status,
    headers: {
      ...SECURITY_HEADERS,
      "Content-Type": "text/html; charset=utf-8",
      "Content-Security-Policy": `default-src 'none'; script-src 'nonce-${n}'; style-src 'nonce-${n}'; img-src 'none'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`,
    },
  });
}

function landingPage() {
  return text(200, "NotchPress sign-in service. https://github.com/dhanson-wp/notchpress\n");
}

// One handler per environment object, so a route module doesn't rebuild it on every request.
const handlers = new WeakMap();

/** For Worker routes: handles `request` with the broker for `env` (Space Variables). */
export function handleWithEnv(request, env) {
  const key = env && typeof env === "object" ? env : EMPTY_ENV;
  let handle = handlers.get(key);
  if (!handle) {
    handle = createBroker(key);
    handlers.set(key, handle);
  }
  return handle(request);
}
const EMPTY_ENV = {};
