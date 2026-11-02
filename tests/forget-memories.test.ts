import { resolveScope } from "../apps/api/src/learning-context";
import { recordSource } from "../apps/api/src/learning-sources";
import { processLearning } from "../apps/api/src/learning-engine";
import { expect, it } from "vitest";
import { z } from "zod";
import { workspace } from "./helpers/workspace";
import { cloudflareWorkspace } from "./helpers/cloudflare";

it("forgets every scope, keeps records, and replays without deleting newer memories", async () => {
  const w = await workspace();
  try {
    const job = await w.createJob();
    for (const context of [
      {},
      { customerId: job.customer_id },
      {
        jobId: job.id,
        customerId: job.customer_id,
        contextVersion: job.context_version,
      },
    ]) {
      expect(
        (
          await w.request("/api/memories", "POST", {
            body: "Keep summaries brief",
            kind: "preference",
            confirmed: true,
            context,
          })
        ).status,
      ).toBe(201);
    }
    await w.db.query(
      "INSERT INTO notes(id,business_id,job_id,author_id,body,customer_id,context_version) VALUES('kept-note','local-business',$1,'local-owner','Keep this site note',$2,$3)",
      [job.id, job.customer_id, job.context_version],
    );
    await w.db.query(
      "INSERT INTO conversations(id,business_id,owner_id,scope_id,scope_generation,channel) VALUES('kept-chat','local-business','local-owner','business',1,'text')",
    );
    await w.db.query(
      "INSERT INTO learning_settings(business_id) VALUES('other-business')",
    );
    await w.db.query(
      "INSERT INTO learning_scopes(id,business_id) VALUES('business','other-business')",
    );
    await w.db.query(
      "INSERT INTO memories(id,business_id,kind,body,source,scope_id,confirmed_by) VALUES('other-memory','other-business','preference','Other private memory','owner_instruction','business','other-owner')",
    );
    const input = { operation: crypto.randomUUID() };
    const response = await w.request("/api/learning/forget", "POST", input);
    expect(response.status, await response.clone().text()).toBe(200);
    expect(await response.json()).toEqual({ ok: true, forgotten: 3 });
    expect(
      (
        await w.db.query(
          "SELECT id FROM memories WHERE business_id='local-business'",
        )
      ).rows,
    ).toEqual([]);
    expect(
      (
        await w.db.query(
          "SELECT body FROM memories WHERE business_id='other-business'",
        )
      ).rows,
    ).toHaveLength(1);
    expect(
      (
        await w.db.query(
          "SELECT id FROM conversations WHERE business_id='local-business'",
        )
      ).rows,
    ).toHaveLength(1);
    expect(
      (await w.db.query("SELECT body FROM notes WHERE id='kept-note'")).rows[0]
        ?.body,
    ).toBe("Keep this site note");
    await w.request("/api/memories", "POST", {
      body: "New memory after reset",
      kind: "preference",
      confirmed: true,
      context: {},
    });
    expect(
      await (await w.request("/api/learning/forget", "POST", input)).json(),
    ).toEqual({ ok: true, forgotten: 3 });
    expect(
      (
        await w.db.query(
          "SELECT id FROM memories WHERE business_id='local-business'",
        )
      ).rows,
    ).toHaveLength(1);
    expect(
      (
        await w.request("/api/learning/forget", "POST", {
          operation: "invalid",
        })
      ).status,
    ).toBe(400);
    await w.db.query(
      "UPDATE memberships SET role='admin' WHERE user_id='local-owner'",
    );
    expect(
      (
        await w.request("/api/learning/forget", "POST", {
          operation: crypto.randomUUID(),
        })
      ).status,
    ).toBe(403);
  } finally {
    await w.close();
  }
});

it("persists the forget receipt in private SQLite and denies another tenant", async () => {
  const runtime = await cloudflareWorkspace();
  try {
    const account = await runtime.login();
    const business = z.object({ id: z.string() }).parse(
      await (
        await account.request("/api/businesses", "POST", {
          name: "Forget fixture",
          country: "IE",
        })
      ).json(),
    ).id;
    const request = (path: string, method = "GET", body?: unknown) =>
      account.request(path, method, body, business);
    expect(
      (
        await request("/api/memories", "POST", {
          body: "Old memory",
          kind: "preference",
          confirmed: true,
          context: {},
        })
      ).status,
    ).toBe(201);
    const input = { operation: crypto.randomUUID() };
    expect(
      await (await request("/api/learning/forget", "POST", input)).json(),
    ).toEqual({ ok: true, forgotten: 1 });
    await request("/api/memories", "POST", {
      body: "New memory",
      kind: "preference",
      confirmed: true,
      context: {},
    });
    await runtime.mf.unsafeEvictDurableObject(
      "margaret-test",
      "BusinessWorkspace",
      { name: business },
    );
    expect(
      await (await request("/api/learning/forget", "POST", input)).json(),
    ).toEqual({ ok: true, forgotten: 1 });
    expect(
      z
        .object({ memories: z.array(z.unknown()) })
        .parse(await (await request("/api/learning/memories")).json()).memories,
    ).toHaveLength(1);
    const other = await runtime.login();
    expect(
      (
        await other.request(
          "/api/learning/forget",
          "POST",
          { operation: crypto.randomUUID() },
          business,
        )
      ).status,
    ).toBe(403);
  } finally {
    await runtime.close();
  }
}, 30000);

it("bulk forgetting cancels an in-flight model result and scrubs old learning sources", async () => {
  const env = {
    OPENAI_API_KEY: "fixture",
    ENABLE_LEARNING: "true",
    LEARNING_MODE: "automatic",
  };
  const w = await workspace(env);
  const p = {
    businessId: "local-business",
    userId: "local-owner",
    role: "owner",
  } as const;
  try {
    const job = await w.createJob();
    await w.request("/api/learning/settings", "PATCH", {
      enabled: true,
      generation: 1,
    });
    const scope = await resolveScope(w.db, p, { customerId: job.customer_id });
    await recordSource(w.db, p, scope, {
      key: "old-interaction",
      group: "old",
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
            await w.request("/api/learning/forget", "POST", {
              operation: crypto.randomUUID(),
            })
          ).status,
        ).toBe(200);
        return [
          {
            category: "detail",
            value: "brief",
            evidence: "Keep it brief",
            explicit: true,
            correction: false,
          },
        ];
      },
    );
    expect((await w.db.query("SELECT * FROM memories")).rows).toEqual([]);
    expect(
      (await w.db.query("SELECT body,version FROM learning_sources")).rows[0],
    ).toMatchObject({ body: "", version: 2 });
    expect(
      (await w.db.query("SELECT state FROM learning_jobs")).rows[0]?.state,
    ).toBe("cancelled");
    const current = await resolveScope(w.db, p, {
      customerId: job.customer_id,
    });
    await recordSource(w.db, p, current, {
      key: "old-interaction",
      group: "old",
      body: "Keep it brief",
    });
    expect(
      (await w.db.query("SELECT * FROM learning_sources")).rows,
    ).toHaveLength(1);
    expect((await w.db.query("SELECT * FROM memories")).rows).toEqual([]);
  } finally {
    await w.close();
  }
});
