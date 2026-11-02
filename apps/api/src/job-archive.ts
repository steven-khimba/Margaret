import type { z } from "zod";
import type { jobArchiveInput } from "../../../packages/domain/src/job-archive";
import { jobRecord } from "../../../packages/domain/src/contracts";
import type { Principal } from "../../../packages/domain/src/index";
import type { Database } from "../../../packages/db/src/index";
import { type Services, fail } from "./context";
import { recordedMutation } from "./recorded-mutation";

export async function listJobs(tx: Database, p: Principal, archived: boolean) {
  const result = await tx.query(
    "SELECT * FROM jobs WHERE business_id=$1 AND archived_at IS " +
      (archived ? "NOT NULL" : "NULL") +
      (p.role === "crew" ? " AND assigned_to=$2" : "") +
      " ORDER BY created_at DESC,id",
    p.role === "crew" ? [p.businessId, p.userId] : [p.businessId],
  );
  const jobs = result.rows.map((row) => jobRecord.passthrough().parse(row));
  if (p.role === "crew") {
    jobs.forEach((job) => delete job.email);
  }
  return jobs;
}

export async function archiveJob(
  services: Services,
  p: Principal,
  jobId: string,
  input: z.infer<typeof jobArchiveInput>,
) {
  services.office(p);
  const { operation, ...change } = input;
  return recordedMutation(
    services,
    p,
    "job-archive:" + operation,
    { jobId, ...change },
    jobRecord.passthrough(),
    async (tx) => {
      const result = await tx.query(
        "UPDATE jobs SET archived_at=$1,version=version+1 WHERE business_id=$2 AND id=$3 AND version=$4 AND customer_id=$5 AND context_version=$6 RETURNING *",
        [
          input.archived ? new Date().toISOString() : null,
          p.businessId,
          jobId,
          input.version,
          input.customerId,
          input.contextVersion,
        ],
      );
      const saved = jobRecord
        .passthrough()
        .parse(
          result.rows[0] ??
            fail(409, "This job changed. Reopen it before trying again."),
        );
      await services.audit(
        tx,
        p,
        input.archived ? "job.archived" : "job.restored",
        jobId,
      );
      return saved;
    },
    async (tx) => {
      const selected = await services.job(tx, p, jobId, { lock: true });
      if (
        selected.customer_id !== input.customerId ||
        selected.context_version !== input.contextVersion
      ) {
        fail(
          409,
          "This job's customer changed. Reopen it before trying again.",
        );
      }
    },
  );
}
