// Spacefast Worker entry point. `sf publish` from this folder detects it.
// Set WPCOM_CLIENT_ID and WPCOM_CLIENT_SECRET as Space Variables; never commit the secret.
import { createBroker } from "./src/broker.js";

let cached;
let cachedEnv;

export default {
  async fetch(request, env) {
    if (!cached || cachedEnv !== env) {
      cached = createBroker(env ?? {});
      cachedEnv = env;
    }
    return cached(request);
  },
};
