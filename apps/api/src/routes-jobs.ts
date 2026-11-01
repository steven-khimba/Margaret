import { required } from "../../../packages/domain/src/required";
import { z } from "zod";
import {
  JobInput,
  JobStatus,
  NoteInput,
  canApprove,
  canTransition,
} from "../../../packages/domain/src/index";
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
                  "SELECT * FROM memories WHERE business_id=$1 ORDER BY created_at DESC",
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
    return c.json(
      await scoped(p, async (tx) => {
        const jobId = id();
        const { rows } = await tx.query(
          "INSERT INTO jobs(id,business_id,customer,email,title,site,trade) VALUES($1,$2,$3,$4,$5,$6,$7) RETURNING *",
          [
            jobId,
            p.businessId,
            input.customer,
            input.email || "",
            input.title,
            input.site,
            input.trade,
          ],
        );
        await audit(tx, p, "job.created", jobId);
        return rows[0];
      }),
      201,
    );
  });
  app.get("/api/jobs/:id", async (c) => {
    const p = c.get("principal");
    return c.json(
      await scoped(p, async (tx) => {
        const j = await job(tx, p, c.req.param("id"));
        const notes = (
          await tx.query(
            "SELECT * FROM notes WHERE business_id=$1 AND job_id=$2 ORDER BY created_at",
            [p.businessId, j.id],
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
    return c.json(
      await scoped(p, async (tx) => {
        await job(tx, p, c.req.param("id"));
        const { rows } = await tx.query(
          "INSERT INTO notes(id,business_id,job_id,author_id,body) VALUES($1,$2,$3,$4,$5) RETURNING *",
          [id(), p.businessId, c.req.param("id"), p.userId, input.text],
        );
        await audit(tx, p, "note.created", required(rows[0]).id);
        return rows[0];
      }),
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
