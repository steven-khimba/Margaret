import { expect, it } from "vitest";
import { z } from "zod";
import { workspace } from "./helpers/workspace";
import { cloudflareWorkspace } from "./helpers/cloudflare";
import { actionRecord, jobDetail } from "../packages/domain/src/contracts";
import { createApp } from "../apps/api/src/server";

async function fixture(storage: string) {
  if (storage === "PostgreSQL") {
    const f = await workspace({ ENABLE_LEARNING: "true" });
    return {
      ...f,
      sourceCount: async () =>
        (await f.db.query("SELECT id FROM learning_sources")).rows.length,
    };
  }
  const runtime = await cloudflareWorkspace(undefined, {
    ENABLE_LEARNING: "true",
  });
  const owner = await runtime.login();
  const business = z.object({ id: z.string() }).parse(
    await (
      await owner.request("/api/businesses", "POST", {
        name: "Retry fixture",
        country: "IE",
      })
    ).json(),
  );
  return {
    request: (
      path: string,
      method = "GET",
      body?: unknown,
      headers?: Record<string, string>,
    ) => owner.request(path, method, body, business.id, headers),
    close: runtime.close,
    sourceCount: async () => {
      const storage = await runtime.mf.unsafeGetDurableObjectStorage(
        "margaret-test",
        "BusinessWorkspace",
        { name: business.id },
      );
      return z
        .array(z.object({ id: z.string() }))
        .parse(await storage.exec("SELECT id FROM learning_sources")).length;
    },
  };
}

it.each(["PostgreSQL", "SQLite"])(
  "%s commits manual saves and their replay receipts once",
  async (storage) => {
    const f = await fixture(storage);
    try {
      await f.request("/api/learning/settings", "PATCH", {
        enabled: true,
        generation: 1,
      });
      const input = { customer: "Customer A", title: "Manual enquiry" };
      const headers = { "Idempotency-Key": crypto.randomUUID() };
      const responses = await Promise.all(
        Array.from({ length: 3 }, async () =>
          f.request("/api/jobs", "POST", input, headers),
        ),
      );
      expect(responses.map((r) => r.status)).toEqual([201, 201, 201]);
      const jobs = await Promise.all(
        responses.map(async (r) =>
          jobDetail.omit({ notes: true, quotes: true }).parse(await r.json()),
        ),
      );
      const job = z
        .object({
          id: z.string(),
          customer_id: z.string(),
          context_version: z.number(),
        })
        .parse(jobs[0]);
      expect(new Set(jobs.map((j) => j.id)).size).toBe(1);
      expect(new Set(jobs.map((j) => j.customer_id)).size).toBe(1);
      expect(
        (
          await f.request(
            "/api/jobs",
            "POST",
            { ...input, title: "Changed" },
            headers,
          )
        ).status,
      ).toBe(409);
      expect(
        (await f.request("/api/jobs", "POST", input, { "Idempotency-Key": "" }))
          .status,
      ).toBe(400);
      const note = {
        text: "Customer A site detail",
        customerId: job.customer_id,
        contextVersion: job.context_version,
      };
      const notePath = `/api/jobs/${job.id}/notes`;
      const noteKey = { "Idempotency-Key": crypto.randomUUID() };
      const saved = await Promise.all(
        Array.from({ length: 3 }, async () =>
          f.request(notePath, "POST", note, noteKey),
        ),
      );
      expect(saved.map((r) => r.status)).toEqual([201, 201, 201]);
      const ids = await Promise.all(
        saved.map(
          async (r) => z.object({ id: z.string() }).parse(await r.json()).id,
        ),
      );
      expect(new Set(ids).size).toBe(1);
      expect(
        (
          await f.request(
            notePath,
            "POST",
            { ...note, text: "Different" },
            noteKey,
          )
        ).status,
      ).toBe(409);
      expect(
        (await f.request(notePath, "POST", note, { "Idempotency-Key": "" }))
          .status,
      ).toBe(400);
      // A later, intentional save of identical text is a separate operation.
      expect(
        (
          await f.request(notePath, "POST", note, {
            "Idempotency-Key": crypto.randomUUID(),
          })
        ).status,
      ).toBe(201);
      const detail = jobDetail.parse(
        await (await f.request(`/api/jobs/${job.id}`)).json(),
      );
      expect(detail.notes).toHaveLength(2);
      expect(await f.sourceCount()).toBe(2);
      const audits = z
        .array(z.object({ kind: z.string() }))
        .parse(await (await f.request("/api/audit")).json());
      expect(audits.filter((a) => a.kind === "job.created")).toHaveLength(1);
      expect(audits.filter((a) => a.kind === "note.created")).toHaveLength(2);
    } finally {
      await f.close();
    }
  },
  60000,
);

it.each(["PostgreSQL", "SQLite"])(
  "%s rejects a stale quote before creating an action or learning source",
  async (storage) => {
    const f = await fixture(storage);
    try {
      await f.request("/api/learning/settings", "PATCH", {
        enabled: true,
        generation: 1,
      });
      const create = async (customer: string) =>
        z
          .object({
            id: z.string(),
            customer_id: z.string(),
            context_version: z.number(),
          })
          .parse(
            await (
              await f.request("/api/jobs", "POST", {
                customer,
                title: "Context fixture",
              })
            ).json(),
          );
      const a = await create("A"),
        b = await create("B");
      const input = {
        customerId: a.customer_id,
        contextVersion: a.context_version,
        version: 1,
        lines: [
          { description: "A private detail", quantity: 1, unitMinor: 100 },
        ],
      };
      const path = `/api/jobs/${a.id}/quotes`;
      const key = { "Idempotency-Key": crypto.randomUUID() };
      expect(
        (
          await f.request(`/api/jobs/${a.id}/customer`, "POST", {
            customerId: b.customer_id,
            version: 1,
          })
        ).status,
      ).toBe(200);
      expect((await f.request(path, "POST", input, key)).status).toBe(409);
      // Relinking back does not make the old generation valid again.
      expect(
        (
          await f.request(`/api/jobs/${a.id}/customer`, "POST", {
            customerId: a.customer_id,
            version: 2,
          })
        ).status,
      ).toBe(200);
      expect((await f.request(path, "POST", input, key)).status).toBe(409);
      expect(
        jobDetail.parse(await (await f.request(`/api/jobs/${a.id}`)).json())
          .quotes,
      ).toEqual([]);
      expect(await f.sourceCount()).toBe(0);
      const current = { ...input, contextVersion: 3 };
      const accepted = await f.request(path, "POST", current, key);
      expect(accepted.status).toBe(201);
      const action = actionRecord.parse(await accepted.json());
      expect(
        actionRecord.parse(
          await (await f.request(path, "POST", current, key)).json(),
        ).id,
      ).toBe(action.id);
      expect(
        (
          await f.request(
            path,
            "POST",
            { version: 2, lines: input.lines },
            { "Idempotency-Key": crypto.randomUUID() },
          )
        ).status,
      ).toBe(400);
      expect(
        (
          await f.request(`/api/actions/${action.id}/approve`, "POST", {
            payloadHash: action.payload_hash,
          })
        ).status,
      ).toBe(200);
    } finally {
      await f.close();
    }
  },
  60000,
);

it("binds manual save receipts to the verified actor and business", async () => {
  const f = await workspace();
  try {
    await f.db.query(
      "INSERT INTO memberships VALUES('local-business','colleague','admin'),('other-business','local-owner','owner')",
    );
    const body = { customer: "Fixture", title: "Same input" };
    const key = { "Idempotency-Key": crypto.randomUUID() };
    const first = z
      .object({ id: z.string() })
      .parse(await (await f.request("/api/jobs", "POST", body, key)).json());
    const colleague = createApp({
      db: f.db,
      local: true,
      authenticate: async () => "colleague",
      env: {},
      publicUrl: "http://localhost",
    });
    expect(
      (
        await colleague.request("http://localhost/api/jobs", {
          method: "POST",
          headers: {
            ...key,
            Authorization: "Bearer fixture",
            "Content-Type": "application/json",
          },
          body: JSON.stringify(body),
        })
      ).status,
    ).toBe(409);
    const other = await f.request("/api/jobs", "POST", body, {
      ...key,
      "X-Business-Id": "other-business",
    });
    expect(other.status).toBe(201);
    expect(z.object({ id: z.string() }).parse(await other.json()).id).not.toBe(
      first.id,
    );
    expect((await f.db.query("SELECT id FROM jobs")).rows).toHaveLength(2);
  } finally {
    await f.close();
  }
});
