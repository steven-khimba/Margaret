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
serve({ fetch: app.fetch, port: 8799, hostname: "127.0.0.1" });
