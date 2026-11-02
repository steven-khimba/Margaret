import { z } from "zod";
import type { Database } from "../../../packages/db/src/index";
import type { Principal } from "../../../packages/domain/src/index";
import {
  relevance,
  type LearningContext,
} from "../../../packages/domain/src/learning";
import { fail } from "./http-error";

export const scopeRecord = z.object({
  id: z.string(),
  customer_id: z.string().nullable(),
  job_id: z.string().nullable(),
  generation: z.number().int(),
});
export type MemoryScope = z.infer<typeof scopeRecord> & {
  context_version: number;
};
export async function owner(
  tx: Database,
  p: Pick<Principal, "businessId" | "userId">,
) {
  return (
    (
      await tx.query(
        "SELECT 1 FROM memberships WHERE business_id=$1 AND user_id=$2 AND role='owner'",
        [p.businessId, p.userId],
      )
    ).rows.length > 0
  );
}
export async function resolveScope(
  tx: Database,
  p: Principal,
  input: LearningContext,
): Promise<MemoryScope> {
  let customerId = input.customerId;
  let contextVersion = 1;
  if (input.jobId) {
    const job = z
      .object({ customer_id: z.string(), context_version: z.number() })
      .parse(
        (
          await tx.query(
            "SELECT customer_id,context_version FROM jobs WHERE business_id=$1 AND id=$2" +
              (p.role === "crew" ? " AND assigned_to=$3" : ""),
            p.role === "crew"
              ? [p.businessId, input.jobId, p.userId]
              : [p.businessId, input.jobId],
          )
        ).rows[0] ?? fail(404, "Job not found"),
      );
    if (
      (customerId && customerId !== job.customer_id) ||
      (input.contextVersion !== undefined &&
        input.contextVersion !== job.context_version)
    ) {
      fail(
        409,
        "This job's customer context changed. Reopen the job before continuing.",
      );
    }
    customerId = job.customer_id;
    contextVersion = job.context_version;
  }
  if (
    customerId &&
    !(
      await tx.query(
        "SELECT id FROM customers WHERE business_id=$1 AND id=$2",
        [p.businessId, customerId],
      )
    ).rows.length
  ) {
    fail(404, "Customer not found");
  }
  const scopeId = input.jobId
    ? "job:" + input.jobId + ":" + contextVersion
    : customerId
      ? "customer:" + customerId
      : "business";
  await tx.query(
    "INSERT INTO learning_scopes(id,business_id,customer_id,job_id) VALUES($1,$2,$3,$4) ON CONFLICT DO NOTHING",
    [scopeId, p.businessId, customerId ?? null, input.jobId ?? null],
  );
  const record = scopeRecord.parse(
    (
      await tx.query(
        "SELECT id,customer_id,job_id,generation FROM learning_scopes WHERE business_id=$1 AND id=$2",
        [p.businessId, scopeId],
      )
    ).rows[0],
  );
  return { ...record, context_version: contextVersion };
}
export async function selectedContext(
  tx: Database,
  p: Principal,
  scope: MemoryScope,
  query: string,
) {
  // Filter by identity in SQL BEFORE relevance ranking. No global customer search.
  const rows = (
    await tx.query(
      "SELECT id,kind,body,version,status,scope_id,category FROM memories WHERE business_id=$1 AND status IN ('confirmed','learned') AND (scope_id='business' OR scope_id=$2 OR scope_id=$3) ORDER BY created_at DESC LIMIT 200",
      [
        p.businessId,
        scope.id,
        scope.customer_id ? "customer:" + scope.customer_id : "business",
      ],
    )
  ).rows;
  const memories = z
    .array(
      z.object({
        id: z.string(),
        kind: z.string(),
        body: z.string(),
        version: z.number(),
        status: z.string(),
        scope_id: z.string(),
        category: z.string(),
      }),
    )
    .parse(rows)
    .sort(
      (a, b) =>
        Number(b.status === "confirmed") - Number(a.status === "confirmed") ||
        relevance(b.body, query) - relevance(a.body, query) ||
        a.id.localeCompare(b.id),
    )
    .slice(0, 30)
    .map((m) => ({
      id: m.id,
      version: m.version,
      kind: m.kind,
      body: m.body,
      scope: m.scope_id,
    }));
  const jobs = scope.customer_id
    ? (
        await tx.query(
          "SELECT id,title,customer,status,site FROM jobs WHERE business_id=$1 AND customer_id=$2" +
            (scope.job_id ? " AND id=$3" : " AND archived_at IS NULL") +
            " ORDER BY created_at DESC LIMIT 10",
          scope.job_id
            ? [p.businessId, scope.customer_id, scope.job_id]
            : [p.businessId, scope.customer_id],
        )
      ).rows
    : [];
  const notes = scope.job_id
    ? (
        await tx.query(
          "SELECT id,body,version FROM notes WHERE business_id=$1 AND job_id=$2 AND customer_id=$3 AND context_version=$4 AND status='active' ORDER BY created_at DESC LIMIT 10",
          [
            p.businessId,
            scope.job_id,
            scope.customer_id,
            scope.context_version,
          ],
        )
      ).rows
    : [];
  return {
    scope: {
      customerId: scope.customer_id,
      jobId: scope.job_id,
      contextVersion: scope.context_version,
    },
    memories,
    jobs,
    notes,
  };
}
