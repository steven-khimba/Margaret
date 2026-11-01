import { serve } from "@hono/node-server";
import { workspace } from "../helpers/workspace";
import { authentication } from "../helpers/authentication";
import { createApp } from "../../apps/api/src/server";
// Isolated test process: captures email instead of delivering it. Never imported by app code.
const fixture = await workspace();
const login = await authentication();
const app = createApp({
  db: fixture.db,
  local: true,
  env: {},
  publicUrl: "http://127.0.0.1:8799",
  authenticate: login.service.authenticate,
  authHandler: login.service.handler,
});
app.get("/test/code", (c) =>
  c.json({ code: login.codes.get(c.req.query("email") || "") || null }),
);
let failNextNote = false;
app.post("/test/fail-next-note", (c) => {
  failNextNote = true;
  return c.json({ ready: true });
});
serve({
  fetch: (request) => {
    if (
      failNextNote &&
      request.method === "POST" &&
      /^\/api\/jobs\/[^/]+\/notes$/.test(new URL(request.url).pathname)
    ) {
      failNextNote = false;
      return Response.json(
        { error: "Test connection failure" },
        { status: 503 },
      );
    }
    return app.fetch(request);
  },
  port: 8799,
  hostname: "127.0.0.1",
});
