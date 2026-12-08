import { test } from "node:test";
import assert from "node:assert/strict";
import callback from "../functions/callback.js";
import exchange from "../functions/exchange.js";
import health from "../functions/health.js";

const env = { WPCOM_CLIENT_ID: "1", WPCOM_CLIENT_SECRET: "s" };

test("Spacefast routes pass the Space Variables through", async () => {
  const h = await health(new Request("https://notchpress.space.fast/health"), { env, params: {} });
  assert.deepEqual(await h.json(), { ok: true, configured: true });
  const bare = await health(new Request("https://notchpress.space.fast/health"), {});
  assert.deepEqual(await bare.json(), { ok: true, configured: false });
  const c = await callback(new Request("https://notchpress.space.fast/callback?code=a&state=b"), { env });
  assert.equal(c.status, 200);
  const e = await exchange(new Request("https://notchpress.space.fast/exchange"), { env });
  assert.equal(e.status, 405);
});
