// Spacefast Worker route: /health. The logic is in src/broker.js.
import { handleWithEnv } from "../src/broker.js";

export default function (request, context) {
  return handleWithEnv(request, context?.env);
}
