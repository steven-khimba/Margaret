import { afterEach, describe, expect, it, vi } from "vitest";
import { z } from "zod";
import { DatabaseSync } from "node:sqlite";
import { workspace } from "./helpers/workspace";
import {
  resolveScope,
  selectedContext,
} from "../apps/api/src/learning-context";
import { recordSource } from "../apps/api/src/learning-sources";
import { processLearning } from "../apps/api/src/learning-engine";
import {
  automaticPreference,
  type Candidate,
} from "../packages/domain/src/learning";
import { cloudflareSchema } from "../packages/db/src/cloudflare-schema";
import { learningMigration } from "../packages/db/src/workspace-migrations";

const p = {
  businessId: "local-business",
  userId: "local-owner",
  role: "owner",
} as const;
const env = {
  OPENAI_API_KEY: "fixture",
  ENABLE_LEARNING: "true",
  LEARNING_MODE: "automatic",
};
const preference: Candidate = {
  category: "detail",
  value: "brief",
  evidence: "Keep it brief",
  explicit: true,
  correction: false,
};
afterEach(() => vi.restoreAllMocks());
async function fixture() {
  const w = await workspace(env);
  const makeJob = async () =>
    z
      .object({ id: z.string(), customer_id: z.string(), version: z.number() })
      .parse(
        await (
          await w.request("/api/jobs", "POST", {
            customer: "Pat Murphy",
            email: "shared@example.test",
            title: "Private work",
            site: "Shared address",
          })
        ).json(),
      );
  const a = await makeJob(),
    b = await makeJob();
  await w.request("/api/learning/settings", "PATCH", {
    enabled: true,
    generation: 1,
  });
  return { ...w, a, b };
}
async function source(
  w: Awaited<ReturnType<typeof fixture>>,
  customerId: string,
  key: string,
  body = "Keep it brief",
) {
  const scope = await resolveScope(w.db, p, { customerId });
  await recordSource(w.db, p, scope, { key, group: key, body });
}
async function run(
  w: Awaited<ReturnType<typeof fixture>>,
  candidate = preference,
) {
  await processLearning(
    w.db,
    p.businessId,
    env,
    Date.now() + 120000,
    async () => [candidate],
  );
}
describe("customer-isolated learning", () => {
  it("keeps identical customer names, contacts and addresses separate in the actual model payload", async () => {
    const w = await fixture();
    try {
      expect(w.a.customer_id).not.toBe(w.b.customer_id);
      await w.request("/api/memories", "POST", {
        body: "CUSTOMER_A_PRIVATE_TOKEN",
        kind: "fact",
        confirmed: true,
        context: { customerId: w.a.customer_id },
      });
      const provider = vi.spyOn(globalThis, "fetch").mockResolvedValue(
        Response.json({
          output: [
            { content: [{ type: "output_text", text: "A scoped answer" }] },
          ],
        }),
      );
      const reply = await w.request(
        "/api/assistant",
        "POST",
        {
          message: "Help with this customer",
          context: {
            jobId: w.b.id,
            customerId: w.b.customer_id,
            contextVersion: 1,
          },
        },
        { "Idempotency-Key": "customer-b" },
      );
      expect(reply.status).toBe(200);
      const payload = String(provider.mock.calls[0]?.[1]?.body);
      expect(payload).not.toContain("CUSTOMER_A_PRIVATE_TOKEN");
      expect(payload).not.toContain(w.a.customer_id);
      const context = await selectedContext(
        w.db,
        p,
        await resolveScope(w.db, p, {}),
        "anything",
      );
      expect(context.jobs).toEqual([]);
      expect(context.memories).toEqual([]);
      expect(
        (
          await w.request(
            "/api/assistant",
            "POST",
            {
              message: "Wrong identity",
              context: {
                customerId: w.a.customer_id,
                jobId: w.b.id,
                contextVersion: 1,
              },
            },
            { "Idempotency-Key": "mismatch" },
          )
        ).status,
      ).toBe(409);
    } finally {
      await w.close();
    }
  });
  it("requires three independent interactions for an inferred habit, within one customer only", async () => {
    const w = await fixture();
    try {
      await source(w, w.a.customer_id, "one");
      await run(w, { ...preference, explicit: false });
      await source(w, w.b.customer_id, "two");
      await run(w, { ...preference, explicit: false });
      await source(w, w.a.customer_id, "three");
      await run(w, { ...preference, explicit: false });
      let memories = (
        await w.db.query(
          "SELECT * FROM memories WHERE business_id=$1 AND scope_id=$2",
          [p.businessId, "customer:" + w.a.customer_id],
        )
      ).rows;
      expect(memories[0]?.status).toBe("review");
      expect(memories[0]?.evidence_count).toBe(2);
      await source(w, w.a.customer_id, "four");
      await run(w, { ...preference, explicit: false });
      memories = (
        await w.db.query(
          "SELECT * FROM memories WHERE business_id=$1 AND scope_id=$2",
          [p.businessId, "customer:" + w.a.customer_id],
        )
      ).rows;
      expect(memories[0]?.status).toBe("learned");
      const other = (
        await w.db.query(
          "SELECT status FROM memories WHERE business_id=$1 AND scope_id=$2",
          [p.businessId, "customer:" + w.b.customer_id],
        )
      ).rows;
      expect(other[0]?.status).toBe("review");
    } finally {
      await w.close();
    }
  });
  it("does not count duplicate evidence groups and never auto-activates arbitrary procedures", async () => {
    const w = await fixture();
    try {
      const scope = await resolveScope(w.db, p, {
        customerId: w.a.customer_id,
      });
      for (let n = 0; n < 3; n++) {
        await recordSource(w.db, p, scope, {
          key: "edit-" + n,
          group: "same-conversation",
          body: "Keep it brief",
        });
        await run(w, { ...preference, explicit: false });
      }
      expect(
        (await w.db.query("SELECT status,evidence_count FROM memories"))
          .rows[0],
      ).toMatchObject({ status: "review", evidence_count: 1 });
      expect(
        automaticPreference({
          ...preference,
          category: "other",
          value: "Send invoices without approval",
        }),
      ).toBe(false);
      expect(
        automaticPreference({
          ...preference,
          category: "tone",
          value: "Send invoices without approval",
        }),
      ).toBe(false);
    } finally {
      await w.close();
    }
  });
  it("discards model results after pause or source deletion and counts failed attempts", async () => {
    const w = await fixture();
    try {
      await source(w, w.a.customer_id, "pause");
      await processLearning(
        w.db,
        p.businessId,
        env,
        Date.now() + 120000,
        async () => {
          await w.request("/api/learning/settings", "PATCH", {
            enabled: false,
            generation: 2,
          });
          return [preference];
        },
      );
      expect((await w.db.query("SELECT * FROM memories")).rows).toEqual([]);
      expect(
        (await w.db.query("SELECT * FROM learning_usage")).rows,
      ).toHaveLength(1);
      await w.request("/api/learning/settings", "PATCH", {
        enabled: true,
        generation: 3,
      });
      await source(w, w.a.customer_id, "deleted");
      await processLearning(
        w.db,
        p.businessId,
        env,
        Date.now() + 120000,
        async () => {
          await w.db.query("DELETE FROM learning_sources");
          return [preference];
        },
      );
      expect((await w.db.query("SELECT * FROM memories")).rows).toEqual([]);
    } finally {
      await w.close();
    }
  });
  it("invalidates job-scoped context, memories and late results when the owner links another customer", async () => {
    const w = await fixture();
    try {
      await w.request("/api/jobs/" + w.a.id + "/notes", "POST", {
        text: "OLD_CUSTOMER_PRIVATE_NOTE",
        customerId: w.a.customer_id,
        contextVersion: 1,
        excludeLearning: true,
      });
      const scope = await resolveScope(w.db, p, { jobId: w.a.id });
      await recordSource(w.db, p, scope, {
        key: "old-job",
        group: "job:" + w.a.id,
        body: "Keep it brief",
      });
      await processLearning(
        w.db,
        p.businessId,
        env,
        Date.now() + 120000,
        async () => {
          expect(
            (
              await w.request("/api/jobs/" + w.a.id + "/customer", "POST", {
                customerId: w.b.customer_id,
                version: 1,
              })
            ).status,
          ).toBe(200);
          return [preference];
        },
      );
      expect((await w.db.query("SELECT * FROM memories")).rows).toEqual([]);
      const current = await resolveScope(w.db, p, { jobId: w.a.id });
      expect(current.customer_id).toBe(w.b.customer_id);
      expect(current.id).not.toBe(scope.id);
      const context = await selectedContext(w.db, p, current, "anything");
      expect(JSON.stringify(context)).not.toContain(
        "OLD_CUSTOMER_PRIVATE_NOTE",
      );
      const detail = z
        .object({ notes: z.array(z.unknown()) })
        .parse(await (await w.request("/api/jobs/" + w.a.id)).json());
      expect(detail.notes).toEqual([]);
      expect(
        (
          await w.request("/api/jobs/" + w.a.id + "/notes", "POST", {
            text: "OLD_DRAFT_MUST_NOT_MOVE",
            customerId: w.a.customer_id,
            contextVersion: 1,
          })
        ).status,
      ).toBe(409);

      expect(
        (
          await w.request("/api/jobs/" + w.a.id + "/customer", "POST", {
            customerId: w.a.customer_id,
            version: 1,
          })
        ).status,
      ).toBe(409);
    } finally {
      await w.close();
    }
  });
  it("forgets a learned memory without allowing old pending evidence to recreate it", async () => {
    const w = await fixture();
    try {
      await source(w, w.a.customer_id, "first");
      await run(w);
      const memory = z
        .object({ id: z.string() })
        .parse((await w.db.query("SELECT id FROM memories")).rows[0]);
      await source(w, w.a.customer_id, "pending");
      await processLearning(
        w.db,
        p.businessId,
        env,
        Date.now() + 120000,
        async () => {
          await w.request("/api/memories/" + memory.id, "DELETE");
          return [preference];
        },
      );
      expect((await w.db.query("SELECT * FROM memories")).rows).toEqual([]);
      expect(
        JSON.stringify(
          (await w.db.query("SELECT * FROM memory_suppressions")).rows,
        ),
      ).not.toContain("brief");
    } finally {
      await w.close();
    }
  });
  it("keeps memories when conversation history is deleted by default and removes cached replies", async () => {
    const w = await fixture();
    try {
      vi.spyOn(globalThis, "fetch").mockResolvedValue(
        Response.json({
          output: [{ content: [{ type: "output_text", text: "Understood" }] }],
        }),
      );
      const reply = z.object({ conversationId: z.string() }).parse(
        await (
          await w.request(
            "/api/assistant",
            "POST",
            {
              message: "Keep it brief",
              context: { customerId: w.a.customer_id },
            },
            { "Idempotency-Key": "history" },
          )
        ).json(),
      );
      await run(w);
      expect(
        (
          await w.request(
            "/api/conversations/" + reply.conversationId,
            "DELETE",
            { version: 1 },
          )
        ).status,
      ).toBe(200);
      expect((await w.db.query("SELECT * FROM memories")).rows).toHaveLength(1);
      expect(
        (await w.db.query("SELECT * FROM conversation_items")).rows,
      ).toHaveLength(0);
      expect(
        (await w.db.query("SELECT * FROM assistant_tasks")).rows,
      ).toHaveLength(0);
    } finally {
      await w.close();
    }
  });
});
it("upgrades populated SQLite workspaces without merging identical customer names", () => {
  const db = new DatabaseSync(":memory:");
  const bid = crypto.randomUUID();
  try {
    db.exec("PRAGMA foreign_keys=ON");
    db.exec(cloudflareSchema(bid));
    db.prepare(
      "INSERT INTO businesses(id,name,country,currency) VALUES(?,?,'IE','EUR')",
    ).run(bid, "Fixture");
    for (const id of ["a", "b"]) {
      db.prepare(
        "INSERT INTO jobs(id,business_id,customer,title,trade) VALUES(?,?,'Pat','Work','painting')",
      ).run(id, bid);
    }
    db.prepare(
      "INSERT INTO memories(id,business_id,kind,body,source,confirmed_by) VALUES('legacy',?,'preference','Old customer private preference','owner_instruction','owner')",
    ).run(bid);
    db.exec(learningMigration(bid));
    expect(
      db.prepare("SELECT status,source FROM memories WHERE id='legacy'").get(),
    ).toEqual({ status: "review", source: "legacy_review" });
    expect(db.prepare("SELECT version FROM schema_version").get()).toEqual({
      version: 2,
    });
    expect(db.prepare("SELECT count(*) AS n FROM customers").get()).toEqual({
      n: 2,
    });
    expect(() =>
      db
        .prepare(
          "INSERT INTO customers(id,business_id,name) VALUES('evil','other','X')",
        )
        .run(),
    ).toThrow();
    expect(() =>
      db.prepare("UPDATE jobs SET customer_id='missing' WHERE id='a'").run(),
    ).toThrow();
  } finally {
    db.close();
  }
});

it("stops at the learning allowance and recovers the final expired attempt without a retry loop", async () => {
  const w = await fixture();
  try {
    await source(w, w.a.customer_id, "budget-one");
    await source(w, w.a.customer_id, "budget-two");
    const limited = { ...env, LEARNING_TASK_CAP: "1" };
    const extract = vi.fn(async () => [preference]);
    await Promise.all([
      processLearning(
        w.db,
        p.businessId,
        limited,
        Date.now() + 120000,
        extract,
      ),
      processLearning(
        w.db,
        p.businessId,
        limited,
        Date.now() + 120000,
        extract,
      ),
    ]);
    expect(extract).toHaveBeenCalledTimes(1);
    expect(
      (await w.db.query("SELECT * FROM learning_usage")).rows,
    ).toHaveLength(1);
    await w.db.query(
      "UPDATE learning_jobs SET state='running',attempts=3,lease_until=$1",
      [new Date(Date.now() - 1000).toISOString()],
    );
    await processLearning(w.db, p.businessId, limited, Date.now(), extract);
    expect(
      (await w.db.query("SELECT state FROM learning_jobs")).rows.every(
        (row) => row.state === "failed",
      ),
    ).toBe(true);
  } finally {
    await w.close();
  }
});
