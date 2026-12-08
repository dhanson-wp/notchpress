// Cloudflare Workers entry point. Set the secret with `npx wrangler secret put WPCOM_CLIENT_SECRET`.
import { createBroker } from "./broker.js";

let cached;
let cachedEnv;

export default {
  async fetch(request, env) {
    if (!cached || cachedEnv !== env) {
      cached = createBroker(env);
      cachedEnv = env;
    }
    return cached(request);
  },
};
