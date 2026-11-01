import { z } from "zod";
import type { Database } from "../../../packages/db/src/index";
import type { Principal } from "../../../packages/domain/src/index";
import { owner, resolveScope, type MemoryScope } from "./learning-context";

export async function learningSettings(tx: Database, businessId: string) {
  await tx.query(
    "INSERT INTO learning_settings(business_id) VALUES($1) ON CONFLICT DO NOTHING",
    [businessId],
  );
  return z
    .object({ enabled: z.number(), generation: z.number() })
    .parse(
      (
        await tx.query(
          "SELECT enabled,generation FROM learning_settings WHERE business_id=$1",
          [businessId],
        )
      ).rows[0],
    );
}
export async function recordSource(
  tx: Database,
  p: Principal,
  scope: MemoryScope,
  source: {
    key: string;
    group: string;
    body: string;
    conversationId?: string;
    excluded?: boolean;
  },
) {
  const settings = await learningSettings(tx, p.businessId);
  if (!settings.enabled || source.excluded || !(await owner(tx, p))) {
    return;
  }
  const existing = (
    await tx.query(
      "SELECT id FROM learning_sources WHERE business_id=$1 AND source_key=$2",
      [p.businessId, source.key],
    )
  ).rows[0];
  if (existing) {
    return;
  }
  const sourceId = crypto.randomUUID();
  await tx.query(
    "INSERT INTO learning_sources(id,business_id,owner_id,scope_id,scope_generation,source_key,group_key,conversation_id,job_id,body) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)",
    [
      sourceId,
      p.businessId,
      p.userId,
      scope.id,
      scope.generation,
      source.key,
      source.group,
      source.conversationId ?? null,
      scope.job_id,
      source.body.slice(0, 16000),
    ],
  );
  await tx.query(
    "INSERT INTO learning_jobs(id,business_id,source_id,source_version,settings_generation,due_at) VALUES($1,$2,$3,1,$4,$5)",
    [
      crypto.randomUUID(),
      p.businessId,
      sourceId,
      settings.generation,
      new Date(Date.now() + 30000).toISOString(),
    ],
  );
}
export async function sourceForJob(
  tx: Database,
  p: Principal,
  jobId: string,
  key: string,
  body: string,
  excluded = false,
) {
  const scope = await resolveScope(tx, p, { jobId });
  await recordSource(tx, p, scope, {
    key,
    group: "job:" + jobId,
    body,
    excluded,
  });
}
