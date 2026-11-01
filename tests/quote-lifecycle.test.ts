import { afterAll, beforeAll, it, expect } from "vitest";
import { workspace } from "./helpers/workspace";
let w: Awaited<ReturnType<typeof workspace>>;
beforeAll(async () => {
  w = await workspace();
}, 30000);
afterAll(async () => w.close());
it("cancellation invalidates publication and pending approvals", async () => {
  const job = await w.createJob(),
    published = await w.approve(await w.propose(job.id));
  const pending = await w.propose(job.id, 2);
  const current = await w.readJob(job.id);
  expect(
    (
      await w.request("/api/jobs/" + job.id, "PATCH", {
        version: current.version,
        status: "cancelled",
      })
    ).status,
  ).toBe(200);
  expect((await w.app.request(w.quoteUrl(published))).status).toBe(404);
  expect((await w.accept(w.quoteUrl(published))).status).toBe(409);
  expect(
    (
      await w.request("/api/actions/" + pending.id + "/approve", "POST", {
        payloadHash: pending.payload_hash,
      })
    ).status,
  ).toBe(409);
  const final = await w.readJob(job.id);
  expect(final.status).toBe("cancelled");
  expect(final.published_quote_id).toBeNull();
  expect(
    (
      await w.db.query("SELECT status FROM quotes WHERE job_id=$1", [job.id])
    ).rows.every((q) => q.status === "withdrawn"),
  ).toBe(true);
});
it("SQL acceptance rejects a cancelled job even without route-side invalidation", async () => {
  const job = await w.createJob(),
    published = await w.approve(await w.propose(job.id));
  await w.db.query("UPDATE jobs SET status='cancelled' WHERE id=$1", [job.id]);
  const before = (
    await w.db.query(
      "SELECT id FROM audit WHERE kind='quote.accepted' AND entity_id=$1",
      [published.payload.quoteId],
    )
  ).rows.length;
  expect((await w.accept(w.quoteUrl(published))).status).toBe(409);
  expect(
    (
      await w.db.query("SELECT status FROM quotes WHERE id=$1", [
        published.payload.quoteId,
      ])
    ).rows[0]?.status,
  ).toBe("approved");
  expect(
    (
      await w.db.query(
        "SELECT id FROM audit WHERE kind='quote.accepted' AND entity_id=$1",
        [published.payload.quoteId],
      )
    ).rows.length,
  ).toBe(before);
});
it("a pending quote cannot be published after cancellation", async () => {
  const job = await w.createJob(),
    pending = await w.propose(job.id);
  await w.request("/api/jobs/" + job.id, "PATCH", {
    version: job.version,
    status: "cancelled",
  });
  expect(
    (
      await w.request("/api/actions/" + pending.id + "/approve", "POST", {
        payloadHash: pending.payload_hash,
      })
    ).status,
  ).toBe(409);
  expect(
    (
      await w.db.query("SELECT token_hash FROM quotes WHERE id=$1", [
        pending.payload.quoteId,
      ])
    ).rows[0]?.token_hash,
  ).toBeNull();
});
it("admin drafts and rejected revisions preserve the owner-approved offer", async () => {
  const job = await w.createJob(),
    published = await w.approve(await w.propose(job.id));
  await w.db.query(
    "UPDATE memberships SET role='admin' WHERE user_id='local-owner'",
  );
  let draft: Awaited<ReturnType<typeof w.propose>>;
  try {
    draft = await w.propose(job.id, 2);
    expect(
      (
        await w.request("/api/actions/" + draft.id + "/approve", "POST", {
          payloadHash: draft.payload_hash,
        })
      ).status,
    ).toBe(403);
    const current = await w.readJob(job.id);
    expect(
      (
        await w.request("/api/jobs/" + job.id, "PATCH", {
          version: current.version,
          status: "cancelled",
        })
      ).status,
    ).toBe(403);
    expect((await w.app.request(w.quoteUrl(published))).status).toBe(200);
  } finally {
    await w.db.query(
      "UPDATE memberships SET role='owner' WHERE user_id='local-owner'",
    );
  }
  expect(
    (await w.request("/api/actions/" + draft.id + "/reject", "POST")).status,
  ).toBe(200);
  expect((await w.app.request(w.quoteUrl(published))).status).toBe(200);
  expect((await w.accept(w.quoteUrl(published))).status).toBe(303);
});
it("only owner publication replaces an active link; expiry never revives an older offer", async () => {
  const job = await w.createJob(),
    first = await w.approve(await w.propose(job.id));
  const next = await w.propose(job.id, 2);
  expect((await w.app.request(w.quoteUrl(first))).status).toBe(200);
  const second = await w.approve(next);
  expect((await w.app.request(w.quoteUrl(first))).status).toBe(404);
  expect((await w.accept(w.quoteUrl(first))).status).toBe(409);
  expect((await w.app.request(w.quoteUrl(second))).status).toBe(200);
  await w.db.query(
    "UPDATE quotes SET expires_at=now()-interval '1 minute' WHERE id=$1",
    [second.payload.quoteId],
  );
  expect((await w.app.request(w.quoteUrl(first))).status).toBe(404);
  expect((await w.accept(w.quoteUrl(second))).status).toBe(409);
});
it("acceptance remains idempotent after work progresses", async () => {
  const job = await w.createJob(),
    published = await w.approve(await w.propose(job.id));
  expect((await w.accept(w.quoteUrl(published), "First Signer")).status).toBe(
    303,
  );
  let current = await w.readJob(job.id);
  await w.request("/api/jobs/" + job.id, "PATCH", {
    version: current.version,
    status: "in_progress",
  });
  expect(
    (await w.accept(w.quoteUrl(published), "Different Signer")).status,
  ).toBe(303);
  current = await w.readJob(job.id);
  await w.request("/api/jobs/" + job.id, "PATCH", {
    version: current.version,
    status: "completed",
  });
  expect((await w.accept(w.quoteUrl(published))).status).toBe(303);
  expect(
    (
      await w.db.query("SELECT accepted_name FROM quotes WHERE id=$1", [
        published.payload.quoteId,
      ])
    ).rows[0]?.accepted_name,
  ).toBe("First Signer");
  expect(
    (
      await w.db.query(
        "SELECT id FROM audit WHERE kind='quote.accepted' AND entity_id=$1",
        [published.payload.quoteId],
      )
    ).rows,
  ).toHaveLength(1);
});
