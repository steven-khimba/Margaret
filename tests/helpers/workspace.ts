import { PGlite } from "@electric-sql/pglite";
import { readFile } from "node:fs/promises";
import { z } from "zod";
import { createApp } from "../../apps/api/src/server";
import type { Database } from "../../packages/db/src/index";
import { required } from "../../packages/domain/src/required";
const jobSchema = z.object({
  customer_id: z.string(),
  context_version: z.number(),
  id: z.string(),
  version: z.number(),
  status: z.string(),
  published_quote_id: z.string().nullable(),
});
const actionSchema = z.object({
  id: z.string(),
  status: z.string(),
  payload_hash: z.string(),
  payload: z.object({ quoteId: z.string() }),
  result: z.object({ url: z.string() }).nullable().optional(),
});
export async function workspace(env: Record<string, string | undefined> = {}) {
  const pg = new PGlite();
  await pg.exec(
    await readFile(
      new URL("../../packages/db/schema/postgres.sql", import.meta.url),
      "utf8",
    ),
  );
  await pg.exec(
    "INSERT INTO businesses(id,name,country,currency) VALUES('local-business','Test contractor','IE','EUR'),('other-business','Other contractor','GB','GBP');INSERT INTO memberships VALUES('local-business','local-owner','owner');",
  );
  const db: Database = {
    query: (sql, params) => pg.query<Record<string, unknown>>(sql, params),
    transaction: (fn) =>
      pg.transaction((tx) => {
        const scoped: Database = {
          query: (sql, params) =>
            tx.query<Record<string, unknown>>(sql, params),
          transaction: (inner) => inner(scoped),
        };
        return fn(scoped);
      }),
  };
  const app = createApp({
    db,
    local: true,
    authenticate: async () => "local-owner",
    env,
    publicUrl: "http://localhost",
  });
  const request = (
    path: string,
    method = "GET",
    body?: unknown,
    headers: Record<string, string> = {},
  ) =>
    app.request("http://localhost" + path, {
      method,
      headers: {
        "Content-Type": "application/json",
        Authorization: "Bearer test-fixture",
        "Idempotency-Key": crypto.randomUUID(),
        ...headers,
      },
      ...(body ? { body: JSON.stringify(body) } : {}),
    });
  const createJob = async () =>
    jobSchema.parse(
      await (
        await request("/api/jobs", "POST", {
          customer: "Test customer",
          title: "Painting job",
          trade: "painting",
        })
      ).json(),
    );
  const readJob = async (jobId: string) =>
    jobSchema.parse(await (await request("/api/jobs/" + jobId)).json());
  const propose = async (jobId: string, version = 1) =>
    actionSchema.parse(
      await (
        await request(
          `/api/jobs/${jobId}/quotes`,
          "POST",
          {
            customerId: (await readJob(jobId)).customer_id,
            contextVersion: (await readJob(jobId)).context_version,
            version,
            lines: [
              {
                description: "Paint hall",
                quantity: 1,
                unitMinor: 25000,
                taxBps: 0,
              },
            ],
          },
          { "Idempotency-Key": crypto.randomUUID() },
        )
      ).json(),
    );
  const approve = async (action: z.infer<typeof actionSchema>) => {
    const response = await request(
      `/api/actions/${action.id}/approve`,
      "POST",
      { payloadHash: action.payload_hash },
    );
    if (response.status !== 200) {
      throw new Error("Approval failed: " + (await response.text()));
    }
    return actionSchema.parse(await response.json());
  };
  const quoteUrl = (action: z.infer<typeof actionSchema>) =>
    required(action.result).url;
  const accept = (url: string, name = "Test Customer") =>
    app.request(url, {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({ name }).toString(),
    });
  const close = () => pg.close();
  return {
    pg,
    db,
    app,
    request,
    createJob,
    readJob,
    propose,
    approve,
    quoteUrl,
    accept,
    close,
  };
}
