// Runs the broker as a plain Node 18+ server, for local testing or any host that runs Node.
//
//   WPCOM_CLIENT_ID=… WPCOM_CLIENT_SECRET=… PORT=8787 node src/node.js
//
// Put it behind HTTPS: the app only talks to a broker over https.
import { createServer } from "node:http";
import { createBroker } from "./broker.js";

const handle = createBroker(process.env);
const port = Number(process.env.PORT || 8787);
// Behind a proxy the public origin differs from the socket; PUBLIC_ORIGIN fixes the default /callback.
const publicOrigin = process.env.PUBLIC_ORIGIN;

createServer(async (req, res) => {
  try {
    const origin = publicOrigin || `http://${req.headers.host || `localhost:${port}`}`;
    const chunks = [];
    for await (const chunk of req) {
      chunks.push(chunk);
      if (chunks.reduce((n, c) => n + c.length, 0) > 64 * 1024) {
        res.writeHead(413).end();
        return;
      }
    }
    const hasBody = req.method !== "GET" && req.method !== "HEAD";
    const request = new Request(new URL(req.url, origin), {
      method: req.method,
      headers: req.headers,
      body: hasBody ? Buffer.concat(chunks) : undefined,
    });
    const response = await handle(request);
    res.writeHead(response.status, Object.fromEntries(response.headers));
    res.end(Buffer.from(await response.arrayBuffer()));
  } catch {
    res.writeHead(500).end();
  }
}).listen(port, () => console.log(`NotchPress sign-in service on :${port}`));
