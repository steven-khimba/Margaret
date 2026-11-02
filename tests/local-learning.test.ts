import { afterEach, expect, it, vi } from "vitest";
import { readFile } from "node:fs/promises";
import { z } from "zod";
import { createApp } from "../apps/api/src/server";
import { processLocalLearning } from "../apps/api/src/local-learning";
import { workspace } from "./helpers/workspace";

afterEach(() => vi.restoreAllMocks());
const env = { OPENAI_API_KEY: "synthetic-fixture", ENABLE_LEARNING: "true" };

async function owner(w: Awaited<ReturnType<typeof workspace>>, user: string) {
  const app = createApp({
    db: w.db,
    local: true,
    authenticate: async () => user,
    env,
    publicUrl: "http://localhost",
  });
  let business = "";
  const request = (path: string, method = "GET", body?: unknown) =>
    app.request("http://localhost" + path, {
      method,
      headers: {
        Authorization: "Bearer fixture",
        "Idempotency-Key": crypto.randomUUID(),
        "Content-Type": "application/json",
        ...(business ? { "X-Business-Id": business } : {}),
      },
      ...(body === undefined ? {} : { body: JSON.stringify(body) }),
    });
  business = z.object({ id: z.string() }).parse(
    await (
      await request("/api/businesses", "POST", {
        name: "Learning fixture",
        country: "IE",
      })
    ).json(),
  ).id;
  expect(business).not.toBe("local-business");
  expect((await request("/api/learning/settings")).status).toBe(200);
  expect(
    (
      await request("/api/learning/settings", "PATCH", {
        enabled: true,
        generation: 1,
      })
    ).status,
  ).toBe(200);
  const job = z
    .object({
      id: z.string(),
      customer_id: z.string(),
      context_version: z.number(),
    })
    .parse(
      await (
        await request("/api/jobs", "POST", {
          customer: "Synthetic customer",
          title: "Fixture job",
        })
      ).json(),
    );
  return {
    business,
    note: async (text: string) =>
      expect(
        (
          await request(`/api/jobs/${job.id}/notes`, "POST", {
            text,
            customerId: job.customer_id,
            contextVersion: job.context_version,
          })
        ).status,
      ).toBe(201),
  };
}

it("processes authenticated businesses under their own RLS context and preserves per-business allowances", async () => {
  const w = await workspace(env);
  try {
    const a = await owner(w, "authenticated-a");
    const b = await owner(w, "authenticated-b");
    await a.note("Use a warm tone for A");
    await b.note("Keep B brief");
    await a.note("A second preference");
    await w.pg.exec(
      await readFile(
        new URL("../packages/db/roles.sql", import.meta.url),
        "utf8",
      ),
    );
    await w.pg.exec("SET SESSION AUTHORIZATION margaret_runtime");
    const extract = vi.fn(async () => []);
    await processLocalLearning(
      w.db,
      { ...env, LEARNING_TASK_CAP: "1" },
      Date.now() + 31000,
      extract,
    );
    expect(extract).toHaveBeenCalledTimes(2);
    const states = (business: string) =>
      w.db.transaction(async (tx) => {
        await tx.query("SELECT set_config('app.business_id',$1,true)", [
          business,
        ]);
        return (
          await tx.query(
            "SELECT state FROM learning_jobs WHERE business_id=$1 ORDER BY state",
            [business],
          )
        ).rows;
      });
    expect(await states(a.business)).toEqual([
      { state: "done" },
      { state: "pending" },
    ]);
    expect(await states(b.business)).toEqual([{ state: "done" }]);
    await processLocalLearning(
      w.db,
      { ...env, LEARNING_TASK_CAP: "1" },
      Date.now() + 62000,
      extract,
    );
    expect(extract).toHaveBeenCalledTimes(2);
  } finally {
    await w.pg.exec("RESET SESSION AUTHORIZATION");
    await w.close();
  }
});

it("continues other businesses when one workspace fails and respects disabled configuration", async () => {
  const w = await workspace(env);
  try {
    const a = await owner(w, "authenticated-a");
    await a.note("Keep this business brief");
    // Invalid stored settings makes this workspace fail before extraction. A
    // second workspace still gets its own transaction and completes normally.
    await w.db.query("DELETE FROM learning_settings WHERE business_id=$1", [
      a.business,
    ]);
    const b = await owner(w, "authenticated-b");
    await b.note("Use a warm tone in the other business");
    const errors = vi.spyOn(console, "error").mockImplementation(() => {});
    const extract = vi.fn(async () => []);
    await processLocalLearning(
      w.db,
      { ...env, ENABLE_LEARNING: "false" },
      Date.now() + 31000,
      extract,
    );
    expect(extract).not.toHaveBeenCalled();
    await processLocalLearning(w.db, env, Date.now() + 31000, extract);
    expect(errors).toHaveBeenCalledWith("learning_worker_failed");
    expect(extract).toHaveBeenCalledTimes(1);
    expect(
      (
        await w.db.query(
          "SELECT state FROM learning_jobs WHERE business_id=$1",
          [b.business],
        )
      ).rows[0]?.state,
    ).toBe("done");
  } finally {
    await w.close();
  }
});
