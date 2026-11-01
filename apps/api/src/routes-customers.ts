import { z } from "zod";
import { type Services, fail, id } from "./context";
import { resolveScope } from "./learning-context";
export function registerCustomers({ app, scoped, audit, office }: Services) {
  app.get("/api/customers", async (c) => {
    const p = c.get("principal");
    office(p);
    return c.json(
      await scoped(
        p,
        async (tx) =>
          (
            await tx.query(
              "SELECT id,name,email,site,version FROM customers WHERE business_id=$1 ORDER BY name,id LIMIT 500",
              [p.businessId],
            )
          ).rows,
      ),
    );
  });
  app.post("/api/customers", async (c) => {
    const p = c.get("principal");
    office(p);
    const input = z
      .object({
        name: z.string().trim().min(1).max(160),
        email: z.email().or(z.literal("")).default(""),
        site: z.string().max(500).default(""),
      })
      .strict()
      .parse(await c.req.json());
    return c.json(
      await scoped(p, async (tx) => {
        const customerId = id();
        await tx.query(
          "INSERT INTO customers(id,business_id,name,email,site) VALUES($1,$2,$3,$4,$5)",
          [customerId, p.businessId, input.name, input.email, input.site],
        );
        await audit(tx, p, "customer.created", customerId);
        return { id: customerId, ...input, version: 1 };
      }),
      201,
    );
  });
  app.post("/api/jobs/:id/customer", async (c) => {
    const p = c.get("principal");
    if (p.role !== "owner") {
      fail(403, "Owner access required");
    }
    const input = z
      .object({
        customerId: z.string().min(1),
        version: z.number().int().positive(),
      })
      .strict()
      .parse(await c.req.json());
    return c.json(
      await scoped(p, async (tx) => {
        const jobId = c.req.param("id");
        await tx.query(
          "SELECT id FROM jobs WHERE business_id=$1 AND id=$2 FOR UPDATE",
          [p.businessId, jobId],
        );
        const previous = await resolveScope(tx, p, { jobId });
        const customer =
          (
            await tx.query(
              "SELECT name FROM customers WHERE business_id=$1 AND id=$2",
              [p.businessId, input.customerId],
            )
          ).rows[0] ?? fail(404, "Customer not found");
        if (previous.customer_id === input.customerId) {
          return { linked: true };
        }
        if (
          (
            await tx.query(
              "SELECT id FROM quotes WHERE business_id=$1 AND job_id=$2 LIMIT 1",
              [p.businessId, jobId],
            )
          ).rows.length
        ) {
          fail(
            409,
            "The customer cannot change after a quote exists. Create a separate job instead.",
          );
        }
        const oldCustomer = await resolveScope(tx, p, {
          customerId: z.string().parse(previous.customer_id),
        });
        const updated = await tx.query(
          "UPDATE jobs SET customer_id=$1,customer=$2,version=version+1,context_version=context_version+1 WHERE business_id=$3 AND id=$4 AND version=$5 RETURNING id",
          [
            input.customerId,
            z.string().parse(customer.name),
            p.businessId,
            jobId,
            input.version,
          ],
        );
        if (!updated.rows.length) {
          fail(409, "The job changed. Refresh before linking it.");
        }
        await tx.query(
          "UPDATE learning_scopes SET generation=generation+1 WHERE business_id=$1 AND id=$2",
          [p.businessId, previous.id],
        );
        await tx.query(
          "UPDATE memories SET status='review',scope_id=$1,version=version+1 WHERE business_id=$2 AND scope_id=$3 AND status IN ('confirmed','learned','review')",
          [oldCustomer.id, p.businessId, previous.id],
        );
        await tx.query(
          "UPDATE learning_jobs SET state='cancelled' WHERE business_id=$1 AND source_id IN (SELECT id FROM learning_sources WHERE business_id=$1 AND scope_id=$2)",
          [p.businessId, previous.id],
        );
        await audit(tx, p, "job.customer_linked", jobId);
        return { linked: true };
      }),
    );
  });
}
