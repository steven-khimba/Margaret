import { expect, it } from "vitest";
import { z } from "zod";
import { jobRecord } from "../packages/domain/src/contracts";
import { workspace } from "./helpers/workspace";

function change(
  job: Pick<
    z.infer<typeof jobRecord>,
    "customer_id" | "context_version" | "version"
  >,
  archived = true,
) {
  return {
    operation: crypto.randomUUID(),
    customerId: job.customer_id,
    contextVersion: job.context_version,
    version: job.version,
    archived,
  };
}

it("archives and restores without changing work stage, notes, published quotes or their access", async () => {
  const w = await workspace();
  try {
    const job = await w.createJob();
    await w.request(`/api/jobs/${job.id}/notes`, "POST", {
      text: "Keep the gate code in the notebook.",
      customerId: job.customer_id,
      contextVersion: job.context_version,
    });
    const approved = await w.approve(await w.propose(job.id));
    const current = jobRecord.parse(
      await (await w.request(`/api/jobs/${job.id}`)).json(),
    );
    const input = change(current);
    const response = await w.request(
      `/api/jobs/${job.id}/archive`,
      "POST",
      input,
    );
    expect(response.status, await response.clone().text()).toBe(200);
    const archived = jobRecord.parse(await response.json());
    expect(archived).toMatchObject({
      status: current.status,
      published_quote_id: current.published_quote_id,
      customer_id: current.customer_id,
      context_version: current.context_version,
      version: current.version + 1,
    });
    expect(archived.archived_at).toEqual(expect.any(String));
    expect(
      z
        .object({ jobs: z.array(jobRecord) })
        .parse(await (await w.request("/api/bootstrap")).json()).jobs,
    ).toEqual([]);
    expect(await (await w.request("/api/jobs")).json()).toEqual([]);
    expect(
      z
        .array(jobRecord)
        .parse(await (await w.request("/api/jobs?archived=true")).json())
        .map((j) => j.id),
    ).toEqual([job.id]);
    const detail = z
      .object({
        notes: z.array(z.object({ body: z.string() })),
        quotes: z.array(z.object({ status: z.string() })),
      })
      .parse(await (await w.request(`/api/jobs/${job.id}`)).json());
    expect(detail.notes[0]?.body).toBe("Keep the gate code in the notebook.");
    expect(detail.quotes[0]?.status).toBe("approved");
    expect((await w.app.request(w.quoteUrl(approved))).status).toBe(200);
    const restored = jobRecord.parse(
      await (
        await w.request(
          `/api/jobs/${job.id}/archive`,
          "POST",
          change(archived, false),
        )
      ).json(),
    );
    expect(restored.archived_at).toBeNull();
    expect(restored.status).toBe(current.status);
    // A lost reply retried after a later restore must never archive the job again.
    expect(
      jobRecord.parse(
        await (
          await w.request(`/api/jobs/${job.id}/archive`, "POST", input)
        ).json(),
      ),
    ).toEqual(archived);
    expect(
      jobRecord.parse(await (await w.request(`/api/jobs/${job.id}`)).json()),
    ).toMatchObject({ version: restored.version, archived_at: null });
    expect(
      z
        .array(jobRecord)
        .parse(await (await w.request("/api/jobs")).json())
        .map((j) => j.id),
    ).toEqual([job.id]);
    expect(await (await w.request("/api/jobs?archived=true")).json()).toEqual(
      [],
    );
    expect(
      (
        await w.db.query(
          "SELECT kind FROM audit WHERE kind IN ('job.archived','job.restored') ORDER BY created_at",
        )
      ).rows.map((row) => row.kind),
    ).toEqual(["job.archived", "job.restored"]);
  } finally {
    await w.close();
  }
});

it("binds archive changes to version, customer, actor, job and tenant and keeps crew assigned reads", async () => {
  const w = await workspace();
  try {
    const job = jobRecord.parse(
      await (
        await w.request("/api/jobs", "POST", {
          customer: "Niamh Byrne",
          title: "Patio repair",
          email: "office@example.test",
        })
      ).json(),
    );
    const another = await w.createJob();
    const input = change(job);
    expect(
      (
        await w.request(`/api/jobs/${job.id}/archive`, "POST", {
          ...input,
          customerId: another.customer_id,
        })
      ).status,
    ).toBe(409);
    expect(
      (
        await w.request(`/api/jobs/${job.id}/archive`, "POST", {
          ...input,
          contextVersion: 2,
        })
      ).status,
    ).toBe(409);
    expect(
      (
        await w.request(`/api/jobs/${job.id}/archive`, "POST", input, {
          "X-Business-Id": "other-business",
        })
      ).status,
    ).toBe(403);
    await w.db.query(
      "INSERT INTO memberships VALUES('other-business','local-owner','owner')",
    );
    expect(
      (
        await w.request(`/api/jobs/${job.id}/archive`, "POST", input, {
          "X-Business-Id": "other-business",
        })
      ).status,
    ).toBe(404);
    expect(
      await (
        await w.request("/api/jobs?archived=true", "GET", undefined, {
          "X-Business-Id": "other-business",
        })
      ).json(),
    ).toEqual([]);
    await w.db.query(
      "UPDATE memberships SET role='crew' WHERE business_id='local-business'",
    );
    await w.db.query("UPDATE jobs SET assigned_to='local-owner' WHERE id=$1", [
      job.id,
    ]);
    expect(
      (await w.request(`/api/jobs/${job.id}/archive`, "POST", input)).status,
    ).toBe(403);
    const crewJobs = z
      .array(jobRecord)
      .parse(await (await w.request("/api/jobs")).json());
    expect(crewJobs.map((j) => j.id)).toEqual([job.id]);
    expect(crewJobs[0]).not.toHaveProperty("email");
    await w.db.query(
      "UPDATE memberships SET role='admin' WHERE business_id='local-business'",
    );
    expect(
      (await w.request(`/api/jobs/${job.id}/archive`, "POST", input)).status,
    ).toBe(200);
    expect(
      (
        await w.request(`/api/jobs/${job.id}/archive`, "POST", {
          ...input,
          operation: crypto.randomUUID(),
        })
      ).status,
    ).toBe(409);
    expect(
      (
        await w.request(`/api/jobs/${another.id}/archive`, "POST", {
          ...input,
          customerId: another.customer_id,
        })
      ).status,
    ).toBe(409);
    expect(
      (
        await w.request(`/api/jobs/${job.id}/archive`, "POST", {
          ...input,
          archived: false,
        })
      ).status,
    ).toBe(409);
    for (const invalid of [
      { ...input, operation: "invalid" },
      { ...input, archived: "true" },
      { ...input, version: 0 },
    ]) {
      expect(
        (await w.request(`/api/jobs/${job.id}/archive`, "POST", invalid))
          .status,
      ).toBe(400);
    }
    expect((await w.request("/api/jobs?archived=all")).status).toBe(400);
  } finally {
    await w.close();
  }
});

it("serializes competing archive operations and rolls archive back if its audit cannot commit", async () => {
  const w = await workspace();
  try {
    const job = await w.createJob();
    const statuses = await Promise.all(
      [change(job), change(job)].map(
        async (input) =>
          (await w.request(`/api/jobs/${job.id}/archive`, "POST", input))
            .status,
      ),
    );
    expect(statuses.sort()).toEqual([200, 409]);
    const current = jobRecord.parse(
      await (await w.request(`/api/jobs/${job.id}`)).json(),
    );
    await w.db.query(
      "ALTER TABLE audit ADD CONSTRAINT archive_audit_failure CHECK(kind<>'job.restored')",
    );
    const failed = await w.request(
      `/api/jobs/${job.id}/archive`,
      "POST",
      change(current, false),
    );
    expect(failed.status).toBe(500);
    expect(
      jobRecord.parse(await (await w.request(`/api/jobs/${job.id}`)).json()),
    ).toMatchObject({
      version: current.version,
      archived_at: current.archived_at,
    });
  } finally {
    await w.close();
  }
});
