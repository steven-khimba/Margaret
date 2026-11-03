import type { z } from "zod";
import type { Database } from "../../../packages/db/src/index";
import type { Principal } from "../../../packages/domain/src/index";
import type { ScheduleInput } from "../../../packages/domain/src/schedule";
import { jobRecord } from "../../../packages/domain/src/contracts";
import { type Services, fail } from "./context";
export async function updateSchedule(
  { job, audit }: Services,
  tx: Database,
  p: Principal,
  jobId: string,
  input: z.infer<typeof ScheduleInput>,
) {
  const selected = await job(tx, p, jobId, { lock: true });
  if (
    selected.customer_id !== input.customerId ||
    selected.context_version !== input.contextVersion
  ) {
    fail(
      409,
      "This job's customer changed. Reopen the job before changing its planned time.",
    );
  }
  const updated = await tx.query(
    "UPDATE jobs SET scheduled_at=$1,time_zone=$2,duration_minutes=$8,version=version+1 WHERE business_id=$3 AND id=$4 AND version=$5 AND customer_id=$6 AND context_version=$7 RETURNING *",
    [
      input.scheduledAt ? new Date(input.scheduledAt).toISOString() : null,
      input.timeZone,
      p.businessId,
      selected.id,
      input.version,
      input.customerId,
      input.contextVersion,
      input.scheduledAt
        ? input.durationMinutes === undefined
          ? (selected.duration_minutes ?? null)
          : input.durationMinutes
        : null,
    ],
  );
  const saved = jobRecord
    .passthrough()
    .parse(
      updated.rows[0] ??
        fail(409, "This job changed. Reload its planned time before saving."),
    );
  await audit(tx, p, "job.schedule.updated", saved.id);
  return saved;
}
