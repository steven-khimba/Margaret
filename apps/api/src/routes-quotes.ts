import { sourceForJob } from "./learning-sources";
import {
  actionRecord,
  quoteRecord,
} from "../../../packages/domain/src/contracts";
const storedAction = actionRecord
  .extend({ job_id: z.string(), expires_at: z.union([z.string(), z.date()]) })
  .passthrough();
import { required } from "../../../packages/domain/src/required";
import { z } from "zod";
import {
  QuoteSubmission,
  canApprove,
  totals,
} from "../../../packages/domain/src/index";
import { canonical, digest, ProviderUnavailable } from "./providers";
import { type Services, id, fail, esc } from "./context";
export function registerQuotes(services: Services) {
  const { app, config, db, scoped, audit, job, office } = services;
  app.post("/api/jobs/:id/quotes", async (c) => {
    const p = c.get("principal");
    office(p);
    const input = QuoteSubmission.parse(await c.req.json());
    const operation = c.req.header("Idempotency-Key");
    if (!operation || operation.length > 200) {
      fail(400, "A valid Idempotency-Key is required");
    }
    return c.json(
      await scoped(p, async (tx) => {
        const j = await job(tx, p, c.req.param("id"), { lock: true });
        if (
          input.customerId !== j.customer_id ||
          input.contextVersion !== j.context_version
        ) {
          fail(
            409,
            "This job's customer changed. Reopen the job before preparing a quote.",
          );
        }
        if (
          ["accepted", "in_progress", "completed", "cancelled"].includes(
            j.status,
          )
        ) {
          fail(
            409,
            "A variation workflow is required after customer acceptance",
          );
        }
        const existing = (
          await tx.query(
            "SELECT * FROM actions WHERE business_id=$1 AND operation_id=$2",
            [p.businessId, operation],
          )
        ).rows[0];
        if (existing) {
          if (
            existing.job_id !== j.id ||
            canonical(
              z.object({ input: QuoteSubmission }).parse(existing.payload)
                .input,
            ) !== canonical(input)
          ) {
            fail(409, "Operation key was already used for different content");
          }
          return existing;
        }
        const latest = (
          await tx.query(
            "SELECT coalesce(max(version),0)::integer AS version FROM quotes WHERE job_id=$1 AND business_id=$2",
            [j.id, p.businessId],
          )
        ).rows[0]?.version;
        if (input.version !== z.number().int().parse(latest) + 1) {
          fail(
            409,
            "Quote version is stale. Refresh before creating another version.",
          );
        }
        const quoteId = id(),
          actionId = id(),
          amount = totals(input.lines);
        const currency = (
          await tx.query("SELECT currency FROM businesses WHERE id=$1", [
            p.businessId,
          ])
        ).rows[0]?.currency;
        await tx.query(
          "UPDATE actions SET status='superseded' WHERE business_id=$1 AND job_id=$2 AND kind='quote.publish' AND status='awaiting_approval'",
          [p.businessId, j.id],
        );
        await tx.query(
          "INSERT INTO quotes(id,business_id,job_id,version,lines,terms,net,tax,total,currency) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)",
          [
            quoteId,
            p.businessId,
            j.id,
            input.version,
            JSON.stringify(input.lines),
            input.terms,
            amount.net,
            amount.tax,
            amount.total,
            currency,
          ],
        );
        const payload = {
          quoteId,
          version: input.version,
          customer: j.customer,
          title: j.title,
          currency,
          ...amount,
          input,
        };
        const { rows } = await tx.query(
          "INSERT INTO actions(id,business_id,job_id,kind,payload,payload_hash,expires_at,operation_id) VALUES($1,$2,$3,'quote.publish',$4,$5,now()+interval '24 hours',$6) RETURNING *",
          [
            actionId,
            p.businessId,
            j.id,
            JSON.stringify(payload),
            await digest(canonical(payload)),
            operation,
          ],
        );
        await sourceForJob(
          tx,
          p,
          j.id,
          "quote:" + quoteId,
          input.lines.map((line) => line.description).join("\n"),
          input.excludeLearning,
        );
        await audit(tx, p, "quote.proposed", quoteId);
        return rows[0];
      }),
      201,
    );
  });
  app.post("/api/actions/:id/approve", async (c) => {
    const p = c.get("principal");
    if (!canApprove(p.role)) {
      fail(403, "The business owner must approve commercial actions");
    }
    const input = z
      .object({ payloadHash: z.string().length(64) })
      .parse(await c.req.json());
    return c.json(
      await scoped(p, async (tx) => {
        const discovered =
          (
            await tx.query(
              "SELECT job_id FROM actions WHERE id=$1 AND business_id=$2",
              [c.req.param("id"), p.businessId],
            )
          ).rows[0] || fail(404, "Action not found");
        const j = await job(tx, p, z.string().parse(discovered.job_id), {
          lock: true,
        });
        const rawAction =
          (
            await tx.query(
              "SELECT * FROM actions WHERE id=$1 AND business_id=$2 FOR UPDATE",
              [c.req.param("id"), p.businessId],
            )
          ).rows[0] || fail(404, "Action not found");
        const a = storedAction.parse(rawAction);
        if (
          a.payload_hash !== input.payloadHash ||
          (await digest(canonical(rawAction.payload))) !== input.payloadHash
        ) {
          fail(409, "The proposed action has changed");
        }
        if (a.status === "succeeded") {
          return a;
        }
        if (
          a.status !== "awaiting_approval" ||
          new Date(a.expires_at) < new Date()
        ) {
          fail(409, "This approval is no longer valid");
        }
        if (!["enquiry", "visit_planned", "quoted"].includes(j.status)) {
          fail(409, "This job no longer accepts quote publication");
        }
        if (a.kind !== "quote.publish") {
          throw new ProviderUnavailable(z.string().parse(a.kind));
        }
        const q =
          (
            await tx.query(
              "SELECT * FROM quotes WHERE id=$1 AND business_id=$2 FOR UPDATE",
              [a.payload.quoteId, p.businessId],
            )
          ).rows[0] || fail(404, "Quote not found");
        const latest = (
          await tx.query(
            "SELECT max(version)::integer AS version FROM quotes WHERE job_id=$1 AND business_id=$2",
            [q.job_id, p.businessId],
          )
        ).rows[0]?.version;
        if (latest !== q.version || q.status !== "draft") {
          fail(409, "This quote has been superseded");
        }
        const token =
          (config.publicTokenScope ? config.publicTokenScope + "." : "") +
          id() +
          id();
        await tx.query(
          "UPDATE quotes SET status='approved',token_hash=$1,expires_at=now()+interval '30 days' WHERE id=$2 AND business_id=$3",
          [await digest(token), q.id, p.businessId],
        );
        await tx.query(
          "INSERT INTO quote_access_tokens(token_hash,business_id,quote_id) VALUES($1,$2,$3)",
          [await digest(token), p.businessId, q.id],
        );
        await tx.query(
          "UPDATE jobs SET status='quoted',published_quote_id=$3,version=version+1 WHERE id=$1 AND business_id=$2",
          [q.job_id, p.businessId, q.id],
        );
        const result = {
          quoteId: q.id,
          url: config.publicUrl + "/q/" + token,
          delivery: "not_sent",
        };
        const { rows } = await tx.query(
          "UPDATE actions SET status='succeeded',approved_by=$1,result=$2 WHERE id=$3 AND business_id=$4 RETURNING *",
          [p.userId, JSON.stringify(result), a.id, p.businessId],
        );
        await audit(tx, p, "quote.approved", z.string().parse(q.id));
        return rows[0];
      }),
    );
  });
  app.post("/api/actions/:id/reject", async (c) => {
    const p = c.get("principal");
    if (!canApprove(p.role)) {
      fail(403, "Owner access required");
    }
    return c.json(
      await scoped(p, async (tx) => {
        const discovered =
          (
            await tx.query(
              "SELECT job_id FROM actions WHERE id=$1 AND business_id=$2",
              [c.req.param("id"), p.businessId],
            )
          ).rows[0] || fail(404, "Action not found");
        await job(tx, p, z.string().parse(discovered.job_id), { lock: true });
        const { rows } = await tx.query(
          "UPDATE actions SET status='rejected' WHERE id=$1 AND business_id=$2 AND status='awaiting_approval' RETURNING *",
          [c.req.param("id"), p.businessId],
        );
        if (!rows.length) {
          fail(409, "Action is no longer pending");
        }
        await tx.query(
          "UPDATE quotes SET status='rejected' WHERE id=$1 AND business_id=$2 AND status='draft'",
          [
            z.object({ quoteId: z.string() }).parse(required(rows[0]).payload)
              .quoteId,
            p.businessId,
          ],
        );
        await audit(
          tx,
          p,
          "action.rejected",
          z.string().parse(required(rows[0]).id),
        );
        return rows[0];
      }),
    );
  });
  app.get("/q/:token", async (c) => {
    // Public lookup uses a narrow database function in production; never accepts business IDs.
    const rawQuote = (
      await db.query("SELECT * FROM public_quote($1)", [
        await digest(c.req.param("token")),
      ])
    ).rows[0];
    if (!rawQuote) {
      fail(404, "This quote is unavailable or expired");
    }
    const q = quoteRecord.omit({ net: true, tax: true }).parse(rawQuote);
    const money = (v: number) =>
      new Intl.NumberFormat("en-IE", {
        style: "currency",
        currency: q.currency,
      }).format(v / 100);
    return c.html(
      `<!doctype html><html lang="en"><meta name="viewport" content="width=device-width"><title>Quote · Margaret</title><style>body{font:18px system-ui;max-width:700px;margin:60px auto;padding:24px;color:#172b24}li{margin:20px 0}button,input{padding:14px;font:inherit}button{background:#172b24;color:white;border:0}label{display:block;margin:20px 0}</style><h1>Your quote</h1><p>Version ${q.version}</p><ul>${q.lines.map((l) => `<li>${esc(l.description)} · ${l.quantity} × ${money(l.unitMinor)}</li>`).join("")}</ul><h2>${money(q.total)}</h2><p>${esc(q.terms)}</p>${q.status === "accepted" ? "<p>This quote has been accepted.</p>" : `<form method="post"><label>Your full name <input name="name" required maxlength="160"></label><button>Accept this quote</button></form>`}</html>`,
    );
  });
  app.post("/q/:token", async (c) => {
    const data = await c.req.parseBody();
    const name = z.string().trim().min(2).max(160).parse(data.name);
    const result = (
      await db.query("SELECT * FROM accept_public_quote($1,$2)", [
        await digest(c.req.param("token")),
        name,
      ])
    ).rows[0];
    if (!result?.accepted) {
      fail(409, "This quote is unavailable, expired, or superseded");
    }
    return c.redirect("/q/" + c.req.param("token"), 303);
  });
}
