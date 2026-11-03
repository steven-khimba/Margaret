import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { z } from "zod";
import { cloudflareWorkspace } from "./helpers/cloudflare";

describe("Cloudflare business storage", () => {
  let runtime: Awaited<ReturnType<typeof cloudflareWorkspace>>;
  beforeAll(async () => {
    runtime = await cloudflareWorkspace();
  }, 60000);
  afterAll(async () => {
    if (runtime) {
      await runtime.close();
    }
  });
  const recordId = z.object({ id: z.string() });
  const jobRecord = recordId.extend({
    customer_id: z.string(),
    context_version: z.number(),
  });
  const action = z.object({
    id: z.string(),
    payload_hash: z.string(),
    result: z.object({ url: z.string() }).nullable().optional(),
  });
  async function owner() {
    const account = await runtime.login();
    const created = await account.request("/api/businesses", "POST", {
      name: "Cloudflare test business",
      country: "IE",
    });
    expect(created.status).toBe(201);
    const business = recordId.parse(await created.json()).id;
    const request = (
      path: string,
      method = "GET",
      body?: unknown,
      extra?: Record<string, string>,
    ) => account.request(path, method, body, business, extra);
    return { ...account, business, scoped: request };
  }
  it("updates an address in private SQLite only with its current tenant, customer and job version", async () => {
    const a = await owner(),
      b = await owner();
    const created = await a.scoped("/api/jobs", "POST", {
      customer: "Venue",
      title: "Paint gate",
      trade: "painting",
    });
    const job = jobRecord.parse(await created.json());
    const body = {
      customerId: job.customer_id,
      contextVersion: job.context_version,
      version: 1,
      site: "Leinster House, Kildare Street, Dublin 2, D02 XR20",
    };
    const path = `/api/jobs/${job.id}/address`;
    expect((await b.scoped(path, "PATCH", body)).status).toBe(404);
    const saved = await a.scoped(path, "PATCH", body);
    expect(saved.status).toBe(200);
    expect(
      z
        .object({ site: z.string(), version: z.number() })
        .parse(await saved.json()),
    ).toEqual({ site: body.site, version: 2 });
    expect((await a.scoped(path, "PATCH", body)).status).toBe(409);
    expect(
      (
        await a.scoped(path, "PATCH", {
          ...body,
          version: 2,
          customerId: "different",
        })
      ).status,
    ).toBe(409);
  });
  it("saves call attachments inside the private business and retains the read boundary", async () => {
    const a = await owner(),
      b = await owner();
    const job = jobRecord.parse(
      await (
        await a.scoped("/api/jobs", "POST", {
          customer: "Sample venue",
          title: "Site survey",
        })
      ).json(),
    );
    const input = {
      operation: crypto.randomUUID(),
      confirmed: true,
      context: {
        jobId: job.id,
        customerId: job.customer_id,
        contextVersion: job.context_version,
      },
      text: "",
      excludeLearning: true,
      files: [
        {
          id: crypto.randomUUID(),
          name: "Measurements.txt",
          contentType: "text/plain",
          byteCount: 4,
          dataBase64: "dGVzdA==",
        },
      ],
    };
    expect(
      (await b.scoped("/api/voice/attachments", "POST", input)).status,
    ).toBe(404);
    const saved = await a.scoped("/api/voice/attachments", "POST", input);
    expect(saved.status).toBe(201);
    const note = z
      .object({
        id: z.string(),
        attachments: z.array(z.object({ id: z.string(), hash: z.string() })),
      })
      .parse(await saved.json());
    const replay = await a.scoped("/api/voice/attachments", "POST", input);
    expect(z.object({ id: z.string() }).parse(await replay.json()).id).toBe(
      note.id,
    );
    const path = `/api/jobs/${job.id}/notes/${note.id}/files/${note.attachments[0]?.id ?? "missing"}`;
    expect(await (await a.scoped(path)).text()).toBe("test");
    expect((await b.scoped(path)).status).toBe(404);
  });
  it("saves and clears planned times in isolated SQLite with customer and version checks", async () => {
    const a = await owner(),
      b = await owner();
    const created = await a.scoped("/api/jobs", "POST", {
      customer: "Venue",
      title: "Gate",
      phone: "087 123 4567",
      scheduledAt: "2026-11-05T09:00:00+00:00",
      durationMinutes: 480,
      timeZone: "Europe/Dublin",
    });
    const job = jobRecord
      .extend({ scheduled_at: z.string(), duration_minutes: z.number() })
      .parse(await created.json());
    expect(job.scheduled_at).toBe("2026-11-05T09:00:00.000Z");
    expect(job.duration_minutes).toBe(480);
    const input = {
      customerId: job.customer_id,
      contextVersion: job.context_version,
      version: 1,
      scheduledAt: null,
      timeZone: "Europe/Dublin",
    };
    const path = `/api/jobs/${job.id}/schedule`;
    expect((await b.scoped(path, "PATCH", input)).status).toBe(404);
    const saved = await a.scoped(path, "PATCH", input);
    expect(saved.status).toBe(200);
    expect(
      z
        .object({ scheduled_at: z.string().nullable() })
        .parse(await saved.json()).scheduled_at,
    ).toBeNull();
    expect((await a.scoped(path, "PATCH", input)).status).toBe(409);
    const voice = {
      operation: crypto.randomUUID(),
      confirmed: true,
      jobId: job.id,
      change: {
        ...input,
        version: 2,
        scheduledAt: "2026-11-06T08:00:00Z",
        durationMinutes: 240,
      },
    };
    expect((await b.scoped("/api/voice/schedule", "POST", voice)).status).toBe(
      404,
    );
    const voiceSaved = await a.scoped("/api/voice/schedule", "POST", voice);
    expect(voiceSaved.status).toBe(200);
    const result = jobRecord.passthrough().parse(await voiceSaved.json());
    expect(result.version).toBe(3);
    expect(result.duration_minutes).toBe(240);
    const replay = await a.scoped("/api/voice/schedule", "POST", voice);
    expect(replay.status).toBe(200);
    expect(await replay.json()).toEqual(result);
    const customer = await a.scoped(`/api/customers/${job.customer_id}`);
    expect(
      z.object({ phone: z.string() }).parse(await customer.json()).phone,
    ).toBe("+353871234567");

    expect(
      (
        await a.scoped(path, "PATCH", {
          ...input,
          version: 2,
          customerId: "other",
        })
      ).status,
    ).toBe(409);
  });
  it("authenticates in D1 and isolates private business storage, including spoofed internal headers", async () => {
    const a = await owner(),
      b = await owner();
    const jobResponse = await a.scoped("/api/jobs", "POST", {
      customer: "Test customer",
      title: "Paint hall",
      trade: "painting",
    });
    expect(jobResponse.status).toBe(201);
    const job = jobRecord.parse(await jobResponse.json());
    const note = await a.scoped(`/api/jobs/${job.id}/notes`, "POST", {
      text: "Keep the original finish",
      customerId: job.customer_id,
      contextVersion: 1,
    });
    expect(note.status).toBe(201);
    expect((await b.scoped(`/api/jobs/${job.id}`)).status).toBe(404);
    expect(
      (await b.request("/api/bootstrap", "GET", undefined, a.business)).status,
    ).toBe(403);
    const fake = await b.scoped("/api/bootstrap", "GET", undefined, {
      "X-Margaret-Workspace": JSON.stringify({
        principal: { userId: a.user.id, businessId: a.business, role: "owner" },
      }),
    });
    expect(fake.status).toBe(200);
    expect(
      z.object({ jobs: z.array(z.unknown()) }).parse(await fake.json()).jobs,
    ).toHaveLength(0);
    const detail = await a.scoped(`/api/jobs/${job.id}`);
    expect(
      z
        .object({ notes: z.array(z.object({ body: z.string() })) })
        .parse(await detail.json()).notes[0]?.body,
    ).toBe("Keep the original finish");
    expect(
      (await runtime.mf.dispatchFetch(runtime.origin + "/api/bootstrap"))
        .status,
    ).toBe(401);
  }, 30000);
  it("rolls back failed writes, rejects wrong tenant IDs and persists across object eviction", async () => {
    const a = await owner();
    expect((await a.scoped("/api/bootstrap")).status).toBe(200);
    const storage = await runtime.mf.unsafeGetDurableObjectStorage(
      "margaret-test",
      "BusinessWorkspace",
      { name: a.business },
    );
    await expect(
      storage.exec(
        "INSERT INTO jobs(id,business_id,customer,title,trade) VALUES(?,?,?,?,?)",
        crypto.randomUUID(),
        crypto.randomUUID(),
        "Fixture",
        "Wrong tenant",
        "painting",
      ),
    ).rejects.toThrow();
    await storage.exec(
      "CREATE TRIGGER fail_audit BEFORE INSERT ON audit BEGIN SELECT RAISE(ABORT,'fixture failure'); END",
    );
    const input = { customer: "Fixture", title: "Rollback", trade: "painting" };
    const key = { "Idempotency-Key": crypto.randomUUID() };
    expect((await a.scoped("/api/jobs", "POST", input, key)).status).toBe(500);
    expect(await storage.exec("SELECT id FROM jobs")).toEqual([]);
    expect(await storage.exec("SELECT id FROM customers")).toEqual([]);
    expect(await storage.exec("SELECT id FROM assistant_tasks")).toEqual([]);
    await storage.exec("DROP TRIGGER fail_audit");
    const job = jobRecord.parse(
      await (await a.scoped("/api/jobs", "POST", input, key)).json(),
    );
    await runtime.mf.unsafeEvictDurableObject(
      "margaret-test",
      "BusinessWorkspace",
      { name: a.business },
    );
    expect((await a.scoped(`/api/jobs/${job.id}`)).status).toBe(200);
    expect(
      jobRecord.parse(
        await (await a.scoped("/api/jobs", "POST", input, key)).json(),
      ).id,
    ).toBe(job.id);
    expect((await a.scoped("/api/export")).headers.get("Cache-Control")).toBe(
      "no-store",
    );
  }, 30000);
  it("enforces crew permissions and checks revoked membership on the next request", async () => {
    const a = await owner(),
      crew = await runtime.login();
    await runtime.directory
      .prepare("INSERT INTO memberships VALUES(?,?,'crew')")
      .bind(a.business, crew.user.id)
      .run();
    const job = jobRecord.parse(
      await (
        await a.scoped("/api/jobs", "POST", {
          customer: "Fixture",
          title: "Private job",
          trade: "painting",
          email: "private@example.test",
        })
      ).json(),
    );
    const request = (path: string, method = "GET", body?: unknown) =>
      crew.request(path, method, body, a.business);
    expect((await request(`/api/jobs/${job.id}`)).status).toBe(404);
    const storage = await runtime.mf.unsafeGetDurableObjectStorage(
      "margaret-test",
      "BusinessWorkspace",
      { name: a.business },
    );
    await storage.exec(
      "UPDATE jobs SET assigned_to=? WHERE id=?",
      crew.user.id,
      job.id,
    );
    const detail = await request(`/api/jobs/${job.id}`);
    expect(detail.status).toBe(200);
    expect(await detail.json()).not.toHaveProperty("email");
    expect(
      (
        await request(`/api/jobs/${job.id}/notes`, "POST", {
          text: "Assigned crew note",
          customerId: job.customer_id,
          contextVersion: 1,
        })
      ).status,
    ).toBe(201);
    expect(
      (
        await request("/api/jobs", "POST", {
          customer: "Fixture",
          title: "Denied",
          trade: "painting",
        })
      ).status,
    ).toBe(403);
    expect((await request("/api/export")).status).toBe(403);
    await runtime.directory
      .prepare("DELETE FROM memberships WHERE business_id=? AND user_id=?")
      .bind(a.business, crew.user.id)
      .run();
    expect((await request(`/api/jobs/${job.id}`)).status).toBe(403);
  }, 30000);
  it("atomically creates one business per owner under concurrent requests", async () => {
    const account = await runtime.login();
    const responses = await Promise.all(
      Array.from({ length: 3 }, () =>
        account.request("/api/businesses", "POST", {
          name: "One business",
          country: "GB",
        }),
      ),
    );
    expect(responses.map((r) => r.status).sort()).toEqual([201, 409, 409]);
    const list = await account.request("/api/businesses");
    expect(z.array(recordId).parse(await list.json())).toHaveLength(1);
  }, 30000);
  it("serializes approvals, keeps quote versions exact and makes acceptance idempotent", async () => {
    const a = await owner();
    const job = jobRecord.parse(
      await (
        await a.scoped("/api/jobs", "POST", {
          customer: "Customer",
          title: "Paint hall",
          trade: "painting",
        })
      ).json(),
    );
    const input = {
      customerId: job.customer_id,
      contextVersion: job.context_version,
      version: 1,
      lines: [
        { description: "Paint", quantity: 1, unitMinor: 12000, taxBps: 0 },
      ],
    };
    const operation = crypto.randomUUID();
    const proposed = await Promise.all(
      Array.from({ length: 2 }, () =>
        a.scoped(`/api/jobs/${job.id}/quotes`, "POST", input, {
          "Idempotency-Key": operation,
        }),
      ),
    );
    expect(proposed.map((r) => r.status)).toEqual([201, 201]);
    const first = action.parse(await proposed[0]?.json()),
      second = action.parse(await proposed[1]?.json());
    expect(first.id).toBe(second.id);
    const approvals = await Promise.all(
      Array.from({ length: 2 }, () =>
        a.scoped(`/api/actions/${first.id}/approve`, "POST", {
          payloadHash: first.payload_hash,
        }),
      ),
    );
    expect(approvals.map((r) => r.status)).toEqual([200, 200]);
    const approved = action.parse(await approvals[0]?.json());
    const url = approved.result?.url;
    expect(url).toContain(a.business + ".");
    if (!url) {
      throw new Error("Missing published quote");
    }
    const other = await owner();
    expect(
      (
        await runtime.mf.dispatchFetch(
          url.replace(a.business + ".", other.business + "."),
        )
      ).status,
    ).toBe(404);
    const accepted = await Promise.all(
      Array.from({ length: 2 }, () =>
        runtime.mf.dispatchFetch(url, {
          method: "POST",
          body: new URLSearchParams({ name: "Test customer" }),
          headers: { "content-type": "application/x-www-form-urlencoded" },
          redirect: "manual",
        }),
      ),
    );
    expect(accepted.map((r) => r.status)).toEqual([303, 303]);
    const audits = z
      .array(z.object({ kind: z.string() }))
      .parse(await (await a.scoped("/api/audit")).json());
    expect(audits.filter((r) => r.kind === "quote.accepted")).toHaveLength(1);
    expect(
      (
        await a.scoped(
          `/api/jobs/${job.id}/quotes`,
          "POST",
          { ...input, version: 2 },
          { "Idempotency-Key": crypto.randomUUID() },
        )
      ).status,
    ).toBe(409);
  }, 30000);
  it("keeps same-name customer memories separate and rejects job/customer mismatches in SQLite", async () => {
    const account = await owner();
    const make = async () =>
      z
        .object({
          id: z.string(),
          customer_id: z.string(),
          version: z.number(),
        })
        .parse(
          await (
            await account.scoped("/api/jobs", "POST", {
              customer: "Same name",
              email: "shared@example.test",
              title: "Private work",
              trade: "painting",
            })
          ).json(),
        );
    const a = await make(),
      b = await make();
    expect(a.customer_id).not.toBe(b.customer_id);
    expect(
      (
        await account.scoped("/api/memories", "POST", {
          body: "Private customer A preference",
          kind: "preference",
          confirmed: true,
          context: { customerId: a.customer_id },
        })
      ).status,
    ).toBe(201);
    const selected = await account.scoped(
      "/api/learning/memories?customerId=" + b.customer_id,
    );
    expect(
      z.object({ memories: z.array(z.unknown()) }).parse(await selected.json())
        .memories,
    ).toEqual([]);
    expect(
      (
        await account.scoped("/api/memories", "POST", {
          body: "Must reject",
          kind: "fact",
          confirmed: true,
          context: {
            customerId: a.customer_id,
            jobId: b.id,
            contextVersion: 1,
          },
        })
      ).status,
    ).toBe(409);
    expect(
      (
        await account.scoped("/api/jobs/" + a.id + "/customer", "POST", {
          customerId: b.customer_id,
          version: a.version,
        })
      ).status,
    ).toBe(200);
    expect(
      z
        .object({ customer_id: z.string() })
        .parse(await (await account.scoped("/api/jobs/" + a.id)).json())
        .customer_id,
    ).toBe(b.customer_id);
  });
});
