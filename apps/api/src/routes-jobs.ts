import { sourceForJob } from "./learning-sources";
import { required } from "../../../packages/domain/src/required";
import { z } from "zod";
import {
  JobInput,
  JobStatus,
  NoteInput,
  canApprove,
  canTransition,
} from "../../../packages/domain/src/index";
import { insertJob } from "./job-creation";
import { jobRecord } from "../../../packages/domain/src/contracts";
import { mutationKey, recordedMutation } from "./recorded-mutation";
import { ProviderUnavailable } from "./providers";
import { type Services, id, fail } from "./context";
export function registerJobs(services: Services) {
  const { app, config, scoped, audit, job, office } = services;
  app.get("/api/bootstrap", async (c) => {
    const p = c.get("principal");
    return c.json(
      await scoped(p, async (tx) => {
        const business = (
          await tx.query(
            "SELECT id,name,country,currency,plan FROM businesses WHERE id=$1",
            [p.businessId],
          )
        ).rows[0];
        const jobs = (
          await tx.query(
            "SELECT * FROM jobs WHERE business_id=$1" +
              (p.role === "crew" ? " AND assigned_to=$2" : "") +
              " ORDER BY created_at DESC",
            p.role === "crew" ? [p.businessId, p.userId] : [p.businessId],
          )
        ).rows;
        if (p.role === "crew") {
          jobs.forEach((j) => delete j.email);
        }
        const actions =
          p.role === "crew"
            ? []
            : (
                await tx.query(
                  "SELECT * FROM actions WHERE business_id=$1 ORDER BY created_at DESC",
                  [p.businessId],
                )
              ).rows;
        const memories =
          p.role === "crew"
            ? []
            : (
                await tx.query(
                  "SELECT * FROM memories WHERE business_id=$1 AND scope_id='business' AND status IN ('confirmed','learned') ORDER BY created_at DESC",
                  [p.businessId],
                )
              ).rows;
        const usage = (
          await tx.query(
            "SELECT kind,coalesce(sum(units),0)::integer AS units FROM usage_ledger WHERE business_id=$1 AND created_at>=date_trunc('month',now()) GROUP BY kind",
            [p.businessId],
          )
        ).rows;
        return {
          business,
          principal: p,
          jobs,
          actions,
          memories,
          usage,
          mode: config.local ? "local" : "production",
          connections:
            p.role === "crew"
              ? []
              : (
                  await tx.query(
                    "SELECT provider,external_id FROM connections WHERE business_id=$1",
                    [p.businessId],
                  )
                ).rows.map((x) => ({ ...x, status: "connected" })),
        };
      }),
    );
  });
  app.post("/api/jobs", async (c) => {
    const p = c.get("principal");
    office(p);
    const input = JobInput.parse(await c.req.json());
    const operation = mutationKey(c.req.header("Idempotency-Key"));
    return c.json(
      await recordedMutation(
        services,
        p,
        "manual-job:" + operation,
        input,
        jobRecord.passthrough(),
        (tx) => insertJob(tx, p, input, audit),
      ),
      201,
    );
  });
  app.get("/api/jobs/:id", async (c) => {
    const p = c.get("principal");
    return c.json(
      await scoped(p, async (tx) => {
        const j = await job(tx, p, c.req.param("id"));
        const expected = z
          .object({
            customerId: z.string().optional(),
            contextVersion: z.coerce.number().int().positive().optional(),
          })
          .parse(c.req.query());
        if (
          (expected.customerId !== undefined &&
            expected.customerId !== j.customer_id) ||
          (expected.contextVersion !== undefined &&
            expected.contextVersion !== j.context_version)
        ) {
          fail(
            409,
            "This job's customer context changed. Reopen the job before reading notes.",
          );
        }
        const notes = (
          await tx.query(
            "SELECT * FROM notes WHERE business_id=$1 AND job_id=$2 AND customer_id=$3 AND context_version=$4 ORDER BY created_at",
            [p.businessId, j.id, j.customer_id, j.context_version],
          )
        ).rows;
        const quotes =
          p.role === "crew"
            ? []
            : (
                await tx.query(
                  "SELECT id,version,lines,terms,net,tax,total,currency,status,accepted_at FROM quotes WHERE business_id=$1 AND job_id=$2 ORDER BY version DESC",
                  [p.businessId, j.id],
                )
              ).rows;
        if (p.role === "crew") {
          delete j.email;
        }
        return { ...j, notes, quotes };
      }),
    );
  });
  app.patch("/api/jobs/:id", async (c) => {
    const p = c.get("principal");
    office(p);
    const input = z
      .object({ version: z.number().int().positive(), status: JobStatus })
      .parse(await c.req.json());
    return c.json(
      await scoped(p, async (tx) => {
        const j = await job(tx, p, c.req.param("id"), { lock: true });
        if (!canTransition(j.status, input.status)) {
          fail(409, "This job cannot move to that stage");
        }
        if (
          input.status === "cancelled" &&
          j.published_quote_id &&
          !canApprove(p.role)
        ) {
          fail(403, "The owner must approve cancellation of a published quote");
        }
        if (input.status === "accepted") {
          fail(409, "Record acceptance through the quote");
        }
        const { rows } = await tx.query(
          "UPDATE jobs SET status=$1,published_quote_id=CASE WHEN $1='cancelled' THEN NULL ELSE published_quote_id END,version=version+1 WHERE id=$2 AND business_id=$3 AND version=$4 RETURNING *",
          [input.status, j.id, p.businessId, input.version],
        );
        if (!rows.length) {
          fail(409, "The job has changed. Refresh before editing.");
        }
        if (input.status === "cancelled") {
          await tx.query(
            "UPDATE actions SET status='cancelled' WHERE job_id=$1 AND business_id=$2 AND status='awaiting_approval'",
            [j.id, p.businessId],
          );
          await tx.query(
            "UPDATE quotes SET status='withdrawn' WHERE job_id=$1 AND business_id=$2 AND status IN ('draft','approved')",
            [j.id, p.businessId],
          );
        }
        await audit(tx, p, "job.updated", j.id);
        return rows[0];
      }),
    );
  });
  app.post("/api/jobs/:id/notes", async (c) => {
    const p = c.get("principal");
    const input = NoteInput.parse(await c.req.json());
    const operation = mutationKey(c.req.header("Idempotency-Key"));
    const jobId = c.req.param("id");
    return c.json(
      await recordedMutation(
        services,
        p,
        "manual-note:" + operation,
        { jobId, ...input },
        z
          .object({
            id: z.string(),
            body: z.string(),
            created_at: z
              .union([z.string(), z.date()])
              .transform((value) =>
                value instanceof Date ? value.toISOString() : value,
              ),
          })
          .passthrough(),
        async (tx) => {
          const { rows } = await tx.query(
            "INSERT INTO notes(id,business_id,job_id,author_id,body,customer_id,context_version) SELECT $1,$2,$3,$4,$5,customer_id,context_version FROM jobs WHERE business_id=$2 AND id=$3 RETURNING *",
            [id(), p.businessId, jobId, p.userId, input.text],
          );
          await sourceForJob(
            tx,
            p,
            jobId,
            "note:" + z.string().parse(required(rows[0]).id),
            input.text,
            input.excludeLearning,
          );
          await audit(
            tx,
            p,
            "note.created",
            z.string().parse(required(rows[0]).id),
          );
          return required(rows[0]);
        },
        async (tx) => {
          const currentJob = await job(tx, p, c.req.param("id"), {
            lock: true,
          });
          if (
            input.customerId === undefined ||
            input.contextVersion === undefined
          ) {
            fail(
              409,
              "Refresh or update Margaret and reopen the job before saving a note.",
            );
          }
          if (
            input.customerId !== currentJob.customer_id ||
            input.contextVersion !== currentJob.context_version
          ) {
            fail(
              409,
              "This job's customer changed. Reopen the job before saving a note.",
            );
          }
        },
      ),
      201,
    );
  });
  app.post("/api/jobs/:id/invoice", async (c) => {
    const p = c.get("principal");
    if (!canApprove(p.role)) {
      fail(403, "Owner access required");
    }
    await scoped(p, (tx) => job(tx, p, c.req.param("id")));
    throw new ProviderUnavailable("Xero invoicing");
  });
}
