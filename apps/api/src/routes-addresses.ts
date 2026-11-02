import { JobAddressInput } from "../../../packages/domain/src/address";
import { jobRecord } from "../../../packages/domain/src/contracts";
import { type Services, fail } from "./context";

export function registerAddresses({
  app,
  scoped,
  job,
  office,
  audit,
}: Services) {
  app.patch("/api/jobs/:id/address", async (c) => {
    const principal = c.get("principal");
    office(principal);
    const input = JobAddressInput.parse(await c.req.json());
    return c.json(
      await scoped(principal, async (tx) => {
        const selected = await job(tx, principal, c.req.param("id"), {
          lock: true,
        });
        if (
          selected.customer_id !== input.customerId ||
          selected.context_version !== input.contextVersion
        ) {
          fail(
            409,
            "This job's customer changed. Reopen the job before changing its address.",
          );
        }
        const updated = await tx.query(
          "UPDATE jobs SET site=$1,version=version+1 WHERE business_id=$2 AND id=$3 AND version=$4 AND customer_id=$5 AND context_version=$6 RETURNING *",
          [
            input.site,
            principal.businessId,
            selected.id,
            input.version,
            input.customerId,
            input.contextVersion,
          ],
        );
        const saved = jobRecord
          .passthrough()
          .parse(
            updated.rows[0] ??
              fail(409, "This job changed. Reopen its address before saving."),
          );
        await audit(tx, principal, "job.address.updated", saved.id);
        return saved;
      }),
    );
  });
}
