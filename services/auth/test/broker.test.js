import { test } from "node:test";
import assert from "node:assert/strict";
import { createBroker, challengeFor, constantTimeEqual, TOKEN_ENDPOINT } from "../src/broker.js";

const ORIGIN = "https://auth.example.com";
const REDIRECT = `${ORIGIN}/callback`;
// The vector NotchPress's own tests use (Tests/NPAuthTests/WPComOAuthTests.swift).
const VERIFIER = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk";
const CHALLENGE = "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM";
const STATE = `nonce123.${CHALLENGE}`;
const ENV = { WPCOM_CLIENT_ID: "12345", WPCOM_CLIENT_SECRET: "s3cret" };

function stubFetch(responder) {
  const calls = [];
  const fetch = async (url, init) => {
    calls.push({ url, init });
    return responder(url, init);
  };
  return { fetch, calls };
}

const tokenOK = () => new Response(JSON.stringify({ access_token: "TOKEN", token_type: "bearer", blog_id: 42, blog_url: "https://x.blog", scope: "global" }), { status: 200 });

function exchangeRequest(body, headers = { "Content-Type": "application/json" }) {
  return new Request(`${ORIGIN}/exchange`, { method: "POST", headers, body: typeof body === "string" ? body : JSON.stringify(body) });
}

const good = { code: "CODE", redirect_uri: REDIRECT, verifier: VERIFIER, state: STATE };

test("challenge matches RFC 7636 and NotchPress", async () => {
  assert.equal(await challengeFor(VERIFIER), CHALLENGE);
});

test("constantTimeEqual", () => {
  assert.ok(constantTimeEqual("abc", "abc"));
  assert.ok(!constantTimeEqual("abc", "abd"));
  assert.ok(!constantTimeEqual("abc", "ab"));
  assert.ok(!constantTimeEqual("abc", undefined));
});

test("exchange: trades the code with the secret and trims the answer", async () => {
  const stub = stubFetch(tokenOK);
  const res = await createBroker(ENV, stub)(exchangeRequest(good));
  assert.equal(res.status, 200);
  assert.deepEqual(await res.json(), { access_token: "TOKEN", blog_id: "42", scope: "global" });
  assert.equal(res.headers.get("cache-control"), "no-store");
  assert.equal(stub.calls.length, 1);
  assert.equal(stub.calls[0].url, TOKEN_ENDPOINT);
  const form = new URLSearchParams(stub.calls[0].init.body);
  assert.deepEqual(Object.fromEntries(form), {
    client_id: "12345", client_secret: "s3cret", redirect_uri: REDIRECT, code: "CODE", grant_type: "authorization_code",
  });
});

test("exchange: blog_id defaults to 0", async () => {
  const stub = stubFetch(() => new Response(JSON.stringify({ access_token: "T" }), { status: 200 }));
  const res = await createBroker(ENV, stub)(exchangeRequest(good));
  assert.deepEqual(await res.json(), { access_token: "T", blog_id: "0", scope: "global" });
});

test("exchange: wrong verifier never reaches WordPress.com", async () => {
  const stub = stubFetch(tokenOK);
  const handle = createBroker(ENV, stub);
  for (const body of [
    { ...good, verifier: "x".repeat(43) },
    { ...good, state: "no-dot-here" },
    { ...good, state: "nonce.short" },
    { ...good, verifier: "short" },
  ]) {
    const res = await handle(exchangeRequest(body));
    assert.equal(res.status, 400);
    assert.deepEqual(await res.json(), { error: "invalid_verifier" });
  }
  assert.equal(stub.calls.length, 0);
});

test("exchange: uses the challenge after the last dot", async () => {
  const stub = stubFetch(tokenOK);
  const res = await createBroker(ENV, stub)(exchangeRequest({ ...good, state: `a.b.${CHALLENGE}` }));
  assert.equal(res.status, 200);
});

test("exchange: redirect must be one the service serves", async () => {
  const stub = stubFetch(tokenOK);
  let res = await createBroker(ENV, stub)(exchangeRequest({ ...good, redirect_uri: "notchpress://oauth/callback" }));
  assert.deepEqual(await res.json(), { error: "invalid_redirect_uri" });
  res = await createBroker(ENV, stub)(exchangeRequest({ ...good, redirect_uri: `${REDIRECT}/` }));
  assert.equal(res.status, 400);
  // An explicit list replaces the default.
  const listed = createBroker({ ...ENV, ALLOWED_REDIRECT_URIS: "notchpress://oauth/callback, http://127.0.0.1:52700/callback" }, stub);
  res = await listed(exchangeRequest({ ...good, redirect_uri: "http://127.0.0.1:52700/callback" }));
  assert.equal(res.status, 200);
  res = await listed(exchangeRequest(good));
  assert.equal(res.status, 400);
  assert.equal(stub.calls.length, 1);
});

test("exchange: malformed requests", async () => {
  const handle = createBroker(ENV, stubFetch(tokenOK));
  assert.equal((await handle(exchangeRequest("not json"))).status, 400);
  assert.equal((await handle(exchangeRequest("[]"))).status, 400);
  assert.equal((await handle(exchangeRequest({ ...good, code: "" }))).status, 400);
  assert.equal((await handle(exchangeRequest({ ...good, code: 5 }))).status, 400);
  assert.equal((await handle(exchangeRequest({ ...good, verifier: undefined }))).status, 400);
  assert.equal((await handle(exchangeRequest(good, { "Content-Type": "text/plain" }))).status, 415);
  assert.equal((await handle(exchangeRequest(JSON.stringify({ ...good, pad: "x".repeat(9000) })))).status, 413);
  const get = await handle(new Request(`${ORIGIN}/exchange`));
  assert.equal(get.status, 405);
});

test("exchange: passes WordPress.com's error code, not its description", async () => {
  const stub = stubFetch(() => new Response(JSON.stringify({ error: "invalid_grant", error_description: "code CODE was used" }), { status: 400 }));
  const res = await createBroker(ENV, stub)(exchangeRequest(good));
  assert.equal(res.status, 400);
  assert.deepEqual(await res.json(), { error: "invalid_grant" });
});

test("exchange: upstream trouble is a bad gateway", async () => {
  let res = await createBroker(ENV, stubFetch(() => new Response("<html>oops", { status: 500 })))(exchangeRequest(good));
  assert.equal(res.status, 502);
  assert.deepEqual(await res.json(), { error: "upstream_error" });
  res = await createBroker(ENV, { fetch: async () => { throw new Error("down"); } })(exchangeRequest(good));
  assert.equal(res.status, 502);
  assert.deepEqual(await res.json(), { error: "upstream_unreachable" });
  res = await createBroker(ENV, stubFetch(() => new Response("{}", { status: 200 })))(exchangeRequest(good));
  assert.equal(res.status, 502);
});

test("exchange: unconfigured service says so", async () => {
  const res = await createBroker({ WPCOM_CLIENT_ID: "1" }, stubFetch(tokenOK))(exchangeRequest(good));
  assert.equal(res.status, 503);
  assert.deepEqual(await res.json(), { error: "not_configured" });
});

test("exchange: never echoes the secret, code or token in errors", async () => {
  const stub = stubFetch(() => new Response(JSON.stringify({ error: "s3cret CODE" }), { status: 400 }));
  const res = await createBroker(ENV, stub)(exchangeRequest(good));
  const body = await res.text();
  assert.ok(!body.includes("s3cret"));
  assert.ok(!body.includes("CODE"));
});

function appLink(html) {
  const m = html.match(/id="open" class="button" href="([^"]+)"/);
  return m ? m[1].replace(/&amp;/g, "&") : null;
}

test("callback: hands the code to the app and says the tab can close", async () => {
  const res = await createBroker(ENV)(new Request(`${REDIRECT}?code=AbC-123&state=${STATE}`));
  assert.equal(res.status, 200);
  assert.match(res.headers.get("content-type"), /text\/html/);
  assert.equal(res.headers.get("referrer-policy"), "no-referrer");
  assert.match(res.headers.get("content-security-policy"), /default-src 'none'/);
  const html = await res.text();
  assert.match(html, /You can close this tab/);
  assert.equal(appLink(html), `notchpress://oauth/callback?code=AbC-123&state=${encodeURIComponent(STATE)}`);
  const n = res.headers.get("content-security-policy").match(/'nonce-([^']+)'/)[1];
  assert.ok(html.includes(`<script nonce="${n}">`));
});

test("callback: cancelled sign-in goes back to the app as access_denied", async () => {
  const res = await createBroker(ENV)(new Request(`${REDIRECT}?error=access_denied&state=s1`));
  const html = await res.text();
  assert.match(html, /Sign-in cancelled/);
  assert.equal(appLink(html), "notchpress://oauth/callback?error=access_denied&state=s1");
});

test("callback: other errors are passed on, odd values replaced", async () => {
  let html = await (await createBroker(ENV)(new Request(`${REDIRECT}?error=invalid_scope&state=s1`))).text();
  assert.match(html, /didn&#39;t finish|didn't finish/);
  assert.equal(appLink(html), "notchpress://oauth/callback?error=invalid_scope&state=s1");
  html = await (await createBroker(ENV)(new Request(`${REDIRECT}?error=%3Cscript%3E`))).text();
  assert.ok(!html.includes("<script>"));
  assert.equal(appLink(html), "notchpress://oauth/callback?error=invalid_request");
});

test("callback: no markup injection through code or state", async () => {
  const res = await createBroker(ENV)(new Request(`${REDIRECT}?code=%22%3E%3Cscript%3Ealert(1)%3C/script%3E&state=x`));
  assert.equal(res.status, 400);
  const html = await res.text();
  assert.ok(!html.includes("alert(1)"));
  assert.equal(appLink(html), null);
  const odd = await (await createBroker(ENV)(new Request(`${REDIRECT}?code=ok&state=%22%3E%3Cb%3E`))).text();
  assert.ok(!odd.includes("<b>"));
  assert.equal(appLink(odd), "notchpress://oauth/callback?code=ok");
});

test("callback: visiting it bare explains itself", async () => {
  const res = await createBroker(ENV)(new Request(REDIRECT));
  assert.equal(res.status, 400);
  assert.match(await res.text(), /Start from the app/);
});

test("callback: APP_CALLBACK_URL changes where the code goes", async () => {
  const html = await (await createBroker({ ...ENV, APP_CALLBACK_URL: "notchpress-dev://oauth/callback" })(new Request(`${REDIRECT}?code=c&state=s`))).text();
  assert.equal(appLink(html), "notchpress-dev://oauth/callback?code=c&state=s");
});

test("health and unknown paths", async () => {
  const handle = createBroker(ENV);
  assert.deepEqual(await (await handle(new Request(`${ORIGIN}/health`))).json(), { ok: true, configured: true });
  assert.deepEqual(await (await createBroker({})(new Request(`${ORIGIN}/health`))).json(), { ok: true, configured: false });
  assert.equal((await handle(new Request(`${ORIGIN}/nope`))).status, 404);
  assert.equal((await handle(new Request(`${ORIGIN}/`))).status, 200);
});
