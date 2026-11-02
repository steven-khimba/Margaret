import { required } from "../packages/domain/src/required";
import type { z } from "zod";
import type { actionRecord } from "../packages/domain/src/contracts";
import { beforeAll, afterAll, describe, it, expect, vi } from "vitest";
import { PGlite, type Transaction } from "@electric-sql/pglite";
import { readFile } from "node:fs/promises";
import { createApp } from "../apps/api/src/server";
import { totals } from "../packages/domain/src/index";
import type { Database } from "../packages/db/src/index";
let pg: PGlite;
let app: ReturnType<typeof createApp>;
let db: Database;
let jobId: string;
let customerId: string;
let action: z.infer<typeof actionRecord>;
const adapt = (p: PGlite | Transaction): Database => ({
  query: (s, v) => p.query<Record<string, unknown>>(s, v),
  transaction: (fn) =>
    "transaction" in p
      ? p.transaction((t: Transaction) => fn(adapt(t)))
      : fn(adapt(p)),
});
async function request(
  path: string,
  method = "GET",
  body?: unknown,
  headers: Record<string, string> = {},
) {
  return app.request("http://localhost" + path, {
    method,
    headers: {
      "Content-Type": "application/json",
      Authorization: "Bearer test-fixture",
      "Idempotency-Key": crypto.randomUUID(),
      ...headers,
    },
    ...(body ? { body: JSON.stringify(body) } : {}),
  });
}
beforeAll(async () => {
  pg = new PGlite();
  db = adapt(pg);
  await pg.exec(
    await readFile(
      new URL("../packages/db/schema/postgres.sql", import.meta.url),
      "utf8",
    ),
  );
  await db.query(
    "INSERT INTO businesses(id,name,country,currency) VALUES('local-business','Test contractor','IE','EUR'),('other','Other business','GB','GBP')",
  );
  await db.query(
    "INSERT INTO memberships VALUES('local-business','local-owner','owner')",
  );
  app = createApp({
    db,
    local: true,
    authenticate: async () => "local-owner",
    env: {},
    publicUrl: "http://localhost",
  });
}, 30000);
afterAll(async () => pg.close());
describe("Business journey and authority", () => {
  it("begins with an honest empty workspace", async () => {
    const r = await request("/api/bootstrap");
    expect(r.status).toBe(200);
    expect((await r.json()).jobs).toEqual([]);
  });
  it("rejects a business the user does not belong to", async () => {
    expect(
      (
        await request("/api/bootstrap", "GET", undefined, {
          "X-Business-Id": "other",
        })
      ).status,
    ).toBe(403);
  });
  it("rejects browser origins outside the application", async () => {
    expect(
      (
        await request("/api/bootstrap", "GET", undefined, {
          Origin: "https://untrusted.example",
        })
      ).status,
    ).toBe(403);
  });
  it("validates and persists an enquiry", async () => {
    expect(
      (await request("/api/jobs", "POST", { title: "Empty customer" })).status,
    ).toBe(400);
    const r = await request("/api/jobs", "POST", {
      title: "Paint hall and landing",
      customer: "Maeve Byrne",
      email: "maeve@example.test",
      site: "Dublin 6",
      trade: "painting",
    });
    expect(r.status).toBe(201);
    const created = await r.json();
    jobId = created.id;
    customerId = created.customer_id;
  });
  it("saves site notes and proposes a deterministic quote", async () => {
    expect(
      (
        await request(`/api/jobs/${jobId}/notes`, "POST", {
          text: "Prepare walls and apply two coats. Customer will choose the colour.",
          customerId,
          contextVersion: 1,
        })
      ).status,
    ).toBe(201);
    const r = await request(
      `/api/jobs/${jobId}/quotes`,
      "POST",
      {
        customerId,
        contextVersion: 1,
        version: 1,
        lines: [
          {
            description: "Preparation and painting",
            quantity: 2,
            unitMinor: 12500,
            taxBps: 1350,
          },
        ],
      },
      { "Idempotency-Key": "quote-one" },
    );
    expect(r.status).toBe(201);
    action = await r.json();
    expect(action.payload.total).toBe(28375);
  });
  it("does not reuse an operation for different content", async () => {
    const r = await request(
      `/api/jobs/${jobId}/quotes`,
      "POST",
      {
        customerId,
        contextVersion: 1,
        version: 1,
        lines: [
          { description: "Changed", quantity: 1, unitMinor: 1, taxBps: 0 },
        ],
      },
      { "Idempotency-Key": "quote-one" },
    );
    expect(r.status).toBe(409);
  });
  it("rejects stale hashes and approves the exact content once", async () => {
    expect(
      (
        await request(`/api/actions/${action.id}/approve`, "POST", {
          payloadHash: "0".repeat(64),
        })
      ).status,
    ).toBe(409);
    const r = await request(`/api/actions/${action.id}/approve`, "POST", {
      payloadHash: action.payload_hash,
    });
    expect(r.status).toBe(200);
    action = await r.json();
    expect(required(action.result).delivery).toBe("not_sent");
    const again = await request(`/api/actions/${action.id}/approve`, "POST", {
      payloadHash: action.payload_hash,
    });
    expect((await again.json()).result.url).toBe(required(action.result).url);
  });
  it("does not accept on link preview; accepts explicit customer submission", async () => {
    const path = new URL(required(action.result).url).pathname;
    expect((await request(path)).status).toBe(200);
    expect(
      (await (await request(`/api/jobs/${jobId}`)).json()).quotes[0].status,
    ).toBe("approved");
    const r = await app.request("http://localhost" + path, {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: "name=Maeve+Byrne",
    });
    expect(r.status).toBe(303);
    const detail = await (await request(`/api/jobs/${jobId}`)).json();
    expect(detail.status).toBe("accepted");
    expect(detail.quotes[0].status).toBe("accepted");
  });
  it("requires proper job transitions and rejects stale versions", async () => {
    const j = await (await request(`/api/jobs/${jobId}`)).json();
    expect(
      (
        await request(`/api/jobs/${jobId}`, "PATCH", {
          version: j.version,
          status: "completed",
        })
      ).status,
    ).toBe(409);
    expect(
      (
        await request(`/api/jobs/${jobId}`, "PATCH", {
          version: j.version,
          status: "in_progress",
        })
      ).status,
    ).toBe(200);
    expect(
      (
        await request(`/api/jobs/${jobId}`, "PATCH", {
          version: j.version,
          status: "completed",
        })
      ).status,
    ).toBe(409);
  });
  it("requires owner confirmation for memories and removes forgotten content", async () => {
    expect(
      (
        await request("/api/memories", "POST", {
          kind: "preference",
          body: "No Friday visits",
          confirmed: false,
        })
      ).status,
    ).toBe(400);
    const m = await (
      await request("/api/memories", "POST", {
        kind: "preference",
        body: "No Friday visits",
        confirmed: true,
      })
    ).json();
    expect((await request("/api/memories/" + m.id, "DELETE")).status).toBe(200);
    expect((await (await request("/api/bootstrap")).json()).memories).toEqual(
      [],
    );
  });
  it("fails closed on provider actions and production authentication", async () => {
    expect((await request(`/api/jobs/${jobId}/invoice`, "POST")).status).toBe(
      503,
    );
    const prod = createApp({ db, env: {}, publicUrl: "https://example.test" });
    expect((await prod.request("http://localhost/api/bootstrap")).status).toBe(
      503,
    );
  });
  it("blocks a crew member from commercial approval and unassigned jobs", async () => {
    await db.query(
      "UPDATE memberships SET role='crew' WHERE user_id='local-owner'",
    );
    expect(
      (
        await request(`/api/actions/${action.id}/approve`, "POST", {
          payloadHash: action.payload_hash,
        })
      ).status,
    ).toBe(403);
    expect((await request(`/api/jobs/${jobId}`)).status).toBe(404);
    const d = await (await request("/api/bootstrap")).json();
    expect(d.jobs).toEqual([]);
    expect(d.actions).toEqual([]);
    await db.query(
      "UPDATE memberships SET role='owner' WHERE user_id='local-owner'",
    );
  });
  it("expires approvals and invalidates links to superseded quotes", async () => {
    const j = await (
      await request("/api/jobs", "POST", {
        customer: "Quote test",
        title: "Supersession test",
        trade: "painting",
      })
    ).json();
    const propose = async (version: number) =>
      await (
        await request(
          `/api/jobs/${j.id}/quotes`,
          "POST",
          {
            customerId: j.customer_id,
            contextVersion: j.context_version,
            version,
            lines: [
              {
                description: "Paint",
                quantity: 1,
                unitMinor: 10000,
                taxBps: 0,
              },
            ],
          },
          { "Idempotency-Key": "supersession-" + version },
        )
      ).json();
    const first = await propose(1);
    const approved = await (
      await request(`/api/actions/${first.id}/approve`, "POST", {
        payloadHash: first.payload_hash,
      })
    ).json();
    expect((await request(new URL(approved.result.url).pathname)).status).toBe(
      200,
    );
    const second = await propose(2);
    expect((await request(new URL(approved.result.url).pathname)).status).toBe(
      200,
    );
    await db.query(
      "UPDATE actions SET expires_at=now()-interval '1 minute' WHERE id=$1",
      [second.id],
    );
    expect(
      (
        await request(`/api/actions/${second.id}/approve`, "POST", {
          payloadHash: second.payload_hash,
        })
      ).status,
    ).toBe(409);
    const third = await propose(3);
    const replacement = await request(
      `/api/actions/${third.id}/approve`,
      "POST",
      { payloadHash: third.payload_hash },
    );
    expect(replacement.status).toBe(200);
    expect((await request(new URL(approved.result.url).pathname)).status).toBe(
      404,
    );
  });
  it("deduplicates text AI work and enforces the business allowance", async () => {
    const connected = createApp({
      db,
      local: true,
      authenticate: async () => "local-owner",
      env: { OPENAI_API_KEY: "test-only", AI_TASK_CAP: "1" },
      publicUrl: "http://localhost",
    });
    const provider = vi.spyOn(globalThis, "fetch").mockResolvedValue(
      new Response(
        JSON.stringify({
          output: [
            {
              content: [
                {
                  type: "output_text",
                  text: "Your painting job is in progress.",
                },
              ],
            },
          ],
        }),
        { status: 200 },
      ),
    );
    try {
      const send = (key: string, message = "What needs attention?") =>
        connected.request("http://localhost/api/assistant", {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            Authorization: "Bearer test-fixture",
            "Idempotency-Key": key,
          },
          body: JSON.stringify({ message }),
        });
      const a = await send("ai-one");
      expect(a.status).toBe(200);
      expect((await a.json()).actionsExecuted).toBe(false);
      expect((await send("ai-one")).status).toBe(200);
      expect(provider).toHaveBeenCalledTimes(1);
      expect((await send("ai-one", "Different content")).status).toBe(409);
      expect((await send("ai-two")).status).toBe(403);
    } finally {
      provider.mockRestore();
    }
  });
  it("enforces database RLS under a non-owner runtime role", async () => {
    await pg.exec(
      "CREATE ROLE test_runtime; GRANT USAGE ON SCHEMA public TO test_runtime; GRANT SELECT ON jobs TO test_runtime; SET ROLE test_runtime;",
    );
    try {
      expect((await db.query("SELECT * FROM jobs")).rows).toHaveLength(0);
      await db.transaction(async (tx) => {
        await tx.query(
          "SELECT set_config('app.business_id','local-business',true)",
        );
        expect(
          (await tx.query("SELECT * FROM jobs")).rows.length,
        ).toBeGreaterThan(0);
      });
      await db.transaction(async (tx) => {
        await tx.query("SELECT set_config('app.business_id','other',true)");
        expect((await tx.query("SELECT * FROM jobs")).rows).toHaveLength(0);
      });
    } finally {
      await pg.exec("RESET ROLE");
    }
  });
});
it("rounds line taxes using integer minor units", () => {
  expect(
    totals([{ description: "x", quantity: 3, unitMinor: 999, taxBps: 2300 }]),
  ).toEqual({ net: 2997, tax: 689, total: 3686 });
});
