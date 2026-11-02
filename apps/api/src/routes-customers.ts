import { z } from "zod";
import {
  CustomerInput,
  CustomerUpdate,
  customerRecord,
  customerPhone,
} from "../../../packages/domain/src/customers";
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
              "SELECT id,name,email,phone,site,version FROM customers WHERE business_id=$1 ORDER BY name,id LIMIT 500",
              [p.businessId],
            )
          ).rows,
      ),
    );
  });
  app.post("/api/customers", async (c) => {
    const p = c.get("principal");
    office(p);
    const input = CustomerInput.parse(await c.req.json());
    return c.json(
      await scoped(p, async (tx) => {
        const business = z
          .object({ country: z.enum(["IE", "GB"]) })
          .parse(
            (
              await tx.query("SELECT country FROM businesses WHERE id=$1", [
                p.businessId,
              ])
            ).rows[0],
          );
        const phone =
          customerPhone(input.phone, business.country) ??
          fail(
            400,
            "Enter a full phone number, including its area or country code.",
          );
        const customerId = id();
        await tx.query(
          "INSERT INTO customers(id,business_id,name,email,site,phone) VALUES($1,$2,$3,$4,$5,$6)",
          [
            customerId,
            p.businessId,
            input.name,
            input.email,
            input.site,
            phone,
          ],
        );
        await audit(tx, p, "customer.created", customerId);
        return { id: customerId, ...input, phone, version: 1 };
      }),
      201,
    );
  });
  app.get("/api/customers/:id", async (c) => {
    const p = c.get("principal");
    office(p);
    return c.json(
      await scoped(p, async (tx) =>
        customerRecord.parse(
          (
            await tx.query(
              "SELECT id,name,email,phone,site,version FROM customers WHERE business_id=$1 AND id=$2",
              [p.businessId, c.req.param("id")],
            )
          ).rows[0] ?? fail(404, "Customer not found"),
        ),
      ),
    );
  });
  app.patch("/api/customers/:id", async (c) => {
    const p = c.get("principal");
    office(p);
    const input = CustomerUpdate.parse(await c.req.json());
    return c.json(
      await scoped(p, async (tx) => {
        // Customer edits, new jobs and relinks share this lock so copied names stay current.
        const business = z
          .object({ country: z.enum(["IE", "GB"]) })
          .parse(
            (
              await tx.query(
                "SELECT country FROM businesses WHERE id=$1 FOR UPDATE",
                [p.businessId],
              )
            ).rows[0],
          );
        const customerId = c.req.param("id");
        const previous = customerRecord.parse(
          (
            await tx.query(
              "SELECT id,name,email,phone,site,version FROM customers WHERE business_id=$1 AND id=$2",
              [p.businessId, customerId],
            )
          ).rows[0] ?? fail(404, "Customer not found"),
        );
        if (previous.version !== input.version) {
          fail(409, "The customer changed. Reload before editing.");
        }
        const phone =
          customerPhone(input.phone, business.country) ??
          fail(
            400,
            "Enter a full phone number, including its area or country code.",
          );
        const saved = customerRecord.parse(
          (
            await tx.query(
              "UPDATE customers SET name=$1,email=$2,phone=$3,site=$4,version=version+1 WHERE business_id=$5 AND id=$6 AND version=$7 RETURNING id,name,email,phone,site,version",
              [
                input.name,
                input.email,
                phone,
                input.site,
                p.businessId,
                customerId,
                input.version,
              ],
            )
          ).rows[0] ??
            fail(409, "The customer changed. Reload before editing."),
        );
        // Contact corrections keep the same identity, job addresses, notes and memory scopes.
        await tx.query(
          "UPDATE jobs SET customer=$1,email=$2,version=version+1 WHERE business_id=$3 AND customer_id=$4",
          [saved.name, saved.email, p.businessId, customerId],
        );
        await audit(tx, p, "customer.updated", customerId, {
          version: saved.version,
        });
        return saved;
      }),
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
        await tx.query("SELECT id FROM businesses WHERE id=$1 FOR UPDATE", [
          p.businessId,
        ]);
        const jobId = c.req.param("id");
        await tx.query(
          "SELECT id FROM jobs WHERE business_id=$1 AND id=$2 FOR UPDATE",
          [p.businessId, jobId],
        );
        const previous = await resolveScope(tx, p, { jobId });
        const customer =
          (
            await tx.query(
              "SELECT name,email FROM customers WHERE business_id=$1 AND id=$2",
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
          "UPDATE jobs SET customer_id=$1,customer=$2,email=$3,version=version+1,context_version=context_version+1 WHERE business_id=$4 AND id=$5 AND version=$6 RETURNING id",
          [
            input.customerId,
            z.string().parse(customer.name),
            z.string().parse(customer.email),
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
