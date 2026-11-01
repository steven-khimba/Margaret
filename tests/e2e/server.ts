import { serve } from "@hono/node-server";
import { workspace } from "../helpers/workspace";
import { authentication } from "../helpers/authentication";
import { createApp } from "../../apps/api/src/server";
// Isolated test process: captures email instead of delivering it. Never imported by app code.
const fixture = await workspace();
const webOrigin =
  "http://127.0.0.1:" + (process.env.MARGARET_E2E_WEB_PORT || "5190");
const login = await authentication(webOrigin);
const app = createApp({
  db: fixture.db,
  local: true,
  env: { WEB_ORIGIN: webOrigin },
  publicUrl:
    "http://127.0.0.1:" + (process.env.MARGARET_E2E_API_PORT || "8799"),
  authenticate: login.service.authenticate,
  authHandler: login.service.handler,
});
app.get("/test/code", (c) =>
  c.json({ code: login.codes.get(c.req.query("email") || "") || null }),
);
// A second membership exercises native business selection without allowing a
// user to create a second owned business or touching any live account.
app.post("/test/second-membership", async (c) => {
  const userId = await login.service.authenticate(c.req.raw);
  if (!userId) {
    return c.json({ error: "Sign in to the test fixture first" }, 401);
  }
  await fixture.db.query(
    "INSERT INTO memberships VALUES('other-business',$1,'crew') ON CONFLICT DO NOTHING",
    [userId],
  );
  return c.json({ ready: true });
});
let holdNextNote = false;
let holdNextDetail = false;
let releaseDetail: (() => void) | undefined;
app.post("/test/hold-next-detail", (c) => {
  holdNextDetail = true;
  return c.json({});
});
app.post("/test/release-detail", (c) => {
  releaseDetail?.();
  releaseDetail = undefined;
  return c.json({});
});
let releaseNote: (() => void) | undefined;
app.post("/test/hold-next-note", (c) => {
  holdNextNote = true;
  return c.json({});
});
app.get("/test/note-pending", (c) =>
  c.json({ pending: releaseNote !== undefined }),
);
app.post("/test/release-note", (c) => {
  releaseNote?.();
  releaseNote = undefined;
  return c.json({});
});
let failNextNote = false;
app.post("/test/fail-next-note", (c) => {
  failNextNote = true;
  return c.json({ ready: true });
});
serve({
  fetch: async (request) => {
    if (
      holdNextDetail &&
      request.method === "GET" &&
      /^\/api\/jobs\/[^/]+$/.test(new URL(request.url).pathname)
    ) {
      holdNextDetail = false;
      const response = await app.fetch(request);
      await new Promise<void>((resolve) => {
        releaseDetail = resolve;
      });
      return response;
    }
    if (
      holdNextNote &&
      request.method === "POST" &&
      /^\/api\/jobs\/[^/]+\/notes$/.test(new URL(request.url).pathname)
    ) {
      holdNextNote = false;
      const response = await app.fetch(request);
      await new Promise<void>((resolve) => {
        releaseNote = resolve;
      });
      return response;
    }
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
  port: Number(process.env.MARGARET_E2E_API_PORT || "8799"),
  hostname: "127.0.0.1",
});
