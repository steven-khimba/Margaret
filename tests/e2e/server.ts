import { serve } from "@hono/node-server";
import { workspace } from "../helpers/workspace";
import { authentication } from "../helpers/authentication";
import { createApp } from "../../apps/api/src/server";
import { z } from "zod";
import { resolveScope } from "../../apps/api/src/learning-context";
import {
  conversation,
  addConversationItem,
} from "../../apps/api/src/learning-conversations";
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
// Stored-access fixture for native disconnect UI; no provider is contacted.
app.post("/test/gmail-connection", async (c) => {
  const input = z.object({ business: z.string() }).parse(await c.req.json());
  const business = z
    .object({ id: z.string() })
    .parse(
      (
        await fixture.db.query(
          "SELECT id FROM businesses WHERE name=$1 ORDER BY created_at DESC LIMIT 1",
          [input.business],
        )
      ).rows[0],
    );
  await fixture.db.query(
    "INSERT INTO connections(business_id,provider,encrypted_tokens,external_id) VALUES($1,'google','unusable-test-fixture','garden@example.test') ON CONFLICT(business_id,provider) DO UPDATE SET external_id=excluded.external_id",
    [business.id],
  );
  return c.json({ ok: true });
});
// Simulate a relink on a second device and retain a real historical conversation.
// This loopback fixture server is never imported by the application graph.
app.post("/test/relink-job", async (c) => {
  const { title } = z.object({ title: z.string() }).parse(await c.req.json());
  const job = z
    .object({
      id: z.string(),
      business_id: z.string(),
      customer_id: z.string(),
      version: z.number(),
    })
    .parse(
      (
        await fixture.db.query(
          "SELECT id,business_id,customer_id,version FROM jobs WHERE title=$1 ORDER BY created_at DESC LIMIT 1",
          [title],
        )
      ).rows[0],
    );
  const owner = z
    .object({ user_id: z.string() })
    .parse(
      (
        await fixture.db.query(
          "SELECT user_id FROM memberships WHERE business_id=$1 AND role='owner'",
          [job.business_id],
        )
      ).rows[0],
    );
  const p = {
    businessId: job.business_id,
    userId: owner.user_id,
    role: "owner",
  } as const;
  const scope = await resolveScope(fixture.db, p, { jobId: job.id });
  const chat = await conversation(fixture.db, p, scope, { excluded: true });
  await addConversationItem(
    fixture.db,
    p.businessId,
    chat.id,
    "fixture:owner",
    "owner",
    "Original customer site discussion",
  );
  const controller = createApp({
    db: fixture.db,
    local: true,
    env: {},
    publicUrl: "http://localhost",
    authenticate: async () => p.userId,
  });
  const headers = {
    Authorization: "Bearer isolated-fixture",
    "Content-Type": "application/json",
    "X-Business-Id": p.businessId,
  };
  const customer = z.object({ id: z.string() }).parse(
    await (
      await controller.request("http://localhost/api/customers", {
        method: "POST",
        headers,
        body: JSON.stringify({ name: "Replacement customer" }),
      })
    ).json(),
  );
  const linked = await controller.request(
    `http://localhost/api/jobs/${job.id}/customer`,
    {
      method: "POST",
      headers,
      body: JSON.stringify({ customerId: customer.id, version: job.version }),
    },
  );
  if (linked.status !== 200) {
    throw new Error("Fixture relink failed");
  }
  return c.json({
    jobId: job.id,
    originalCustomerId: job.customer_id,
    conversationId: chat.id,
  });
});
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
let loseNextDocumentReply = false;
const documentSaveAttempts: { operation: string; documentId: string }[] = [];
app.post("/test/lose-next-document-reply", (c) => {
  loseNextDocumentReply = true;
  documentSaveAttempts.length = 0;
  return c.json({});
});
app.get("/test/document-save-attempts", (c) => c.json(documentSaveAttempts));
let holdNextNote = false;
let holdNextVoice = false;
let releaseVoice: (() => void) | undefined;
app.post("/test/hold-next-voice", (c) => {
  holdNextVoice = true;
  return c.json({});
});
app.post("/test/release-voice", (c) => {
  holdNextVoice = false;
  releaseVoice?.();
  releaseVoice = undefined;
  return c.json({});
});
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
const noteAttempts: { status: number; files: number; issuePaths: string[] }[] =
  [];
app.get("/test/note-attempts", (c) => c.json(noteAttempts));
serve({
  fetch: async (request) => {
    if (
      request.method === "POST" &&
      new URL(request.url).pathname === "/api/documents"
    ) {
      const input = z
        .object({ operation: z.string() })
        .parse(await request.clone().json());
      const response = await app.fetch(request);
      if (response.ok) {
        const saved = z
          .object({ id: z.string() })
          .parse(await response.clone().json());
        documentSaveAttempts.push({
          operation: input.operation,
          documentId: saved.id,
        });
        if (loseNextDocumentReply) {
          loseNextDocumentReply = false;
          return Response.json(
            { error: "Test reply lost after saving" },
            { status: 503 },
          );
        }
      }
      return response;
    }
    if (
      holdNextVoice &&
      request.method === "GET" &&
      new URL(request.url).pathname === "/api/voice"
    ) {
      holdNextVoice = false;
      const paused = new Promise<void>((resolve) => {
        releaseVoice = resolve;
      });
      const response = await app.fetch(request);
      await paused;
      return response;
    }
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
    const response = await app.fetch(request);
    if (
      request.method === "POST" &&
      /^\/api\/jobs\/[^/]+\/notes$/.test(new URL(request.url).pathname)
    ) {
      const raw: unknown = await response.clone().json();
      const parsed = z
        .object({
          attachments: z.array(z.unknown()).optional(),
          issues: z
            .array(
              z.object({ path: z.array(z.union([z.string(), z.number()])) }),
            )
            .optional(),
        })
        .safeParse(raw);
      noteAttempts.push({
        status: response.status,
        files: parsed.data?.attachments?.length ?? 0,
        issuePaths:
          parsed.data?.issues?.map((issue) =>
            issue.path.map(String).join("."),
          ) ?? [],
      });
    }
    return response;
  },
  port: Number(process.env.MARGARET_E2E_API_PORT || "8799"),
  hostname: "127.0.0.1",
});
