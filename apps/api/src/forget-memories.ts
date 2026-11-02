import { z } from "zod";
import { type Services, fail } from "./context";
import type { Principal } from "../../../packages/domain/src/index";
import { owner } from "./learning-context";
import { learningSettings } from "./learning-sources";

export const forgetMemoriesInput = z.object({ operation: z.uuid() }).strict();
const receipt = z.object({ forgotten: z.number().int().nonnegative() });

export async function forgetMemories(
  s: Services,
  p: Principal,
  input: z.infer<typeof forgetMemoriesInput>,
) {
  return s.scoped(p, async (tx) => {
    await tx.query("SELECT id FROM businesses WHERE id=$1 FOR UPDATE", [
      p.businessId,
    ]);
    if (!(await owner(tx, p))) {
      fail(403, "Owner access required");
    }
    const previous = (
      await tx.query(
        "SELECT actor_id,detail FROM audit WHERE business_id=$1 AND kind='memories.forgotten' AND entity_id=$2",
        [p.businessId, input.operation],
      )
    ).rows[0];
    if (previous) {
      if (previous.actor_id !== p.userId) {
        fail(409, "This operation belongs to another owner");
      }
      return { ok: true, ...receipt.parse(previous.detail) };
    }
    await learningSettings(tx, p.businessId);
    // Invalidate reserved model results, including results already outside the database.
    await tx.query(
      "UPDATE learning_settings SET generation=generation+1 WHERE business_id=$1",
      [p.businessId],
    );
    await tx.query(
      "UPDATE learning_jobs SET state='cancelled' WHERE business_id=$1 AND state IN ('pending','running')",
      [p.businessId],
    );
    await tx.query(
      "UPDATE learning_scopes SET generation=generation+1 WHERE business_id=$1",
      [p.businessId],
    );
    // Keep source keys as tombstones so old interactions cannot be imported again.
    await tx.query(
      "UPDATE learning_sources SET body='',version=version+1 WHERE business_id=$1",
      [p.businessId],
    );
    await tx.query("DELETE FROM generated_drafts WHERE business_id=$1", [
      p.businessId,
    ]);
    const result = await tx.query(
      "DELETE FROM memories WHERE business_id=$1 RETURNING id",
      [p.businessId],
    );
    const detail = { forgotten: result.rows.length };
    await s.audit(tx, p, "memories.forgotten", input.operation, detail);
    return { ok: true, ...detail };
  });
}
