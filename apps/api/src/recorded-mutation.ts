import type { z } from "zod";
import type { Database } from "../../../packages/db/src/index";
import type { Principal } from "../../../packages/domain/src/index";
import { type Services, fail, id } from "./context";
import { canonical, digest } from "./providers";

export function mutationKey(value: string | undefined) {
  if (!value || value.length > 200 || !value.trim()) {
    fail(
      400,
      "A valid Idempotency-Key is required. Refresh or update Margaret before saving.",
    );
  }
  return value;
}

/** The mutation, audit and receipt commit together, serialized per business. */
export async function recordedMutation<T>(
  services: Services,
  principal: Principal,
  operation: string,
  input: unknown,
  result: z.ZodType<T>,
  write: (tx: Database) => Promise<unknown>,
  authorize?: (tx: Database) => Promise<void>,
) {
  const hash = await digest(canonical(input));
  return services.scoped(principal, async (tx) => {
    await tx.query("SELECT id FROM businesses WHERE id=$1 FOR UPDATE", [
      principal.businessId,
    ]);
    await authorize?.(tx);
    const existing = (
      await tx.query(
        "SELECT user_id,input_hash,state,result FROM assistant_tasks WHERE business_id=$1 AND operation_id=$2",
        [principal.businessId, operation],
      )
    ).rows[0];
    if (existing) {
      if (
        existing.user_id !== principal.userId ||
        existing.input_hash !== hash
      ) {
        fail(
          409,
          "Operation key was already used for different content or by another person",
        );
      }
      if (existing.state !== "succeeded") {
        fail(409, "This save is still pending");
      }
      return result.parse(existing.result);
    }
    const saved = result.parse(await write(tx));
    await tx.query(
      "INSERT INTO assistant_tasks(id,business_id,user_id,operation_id,input_hash,state,result) VALUES($1,$2,$3,$4,$5,'succeeded',$6)",
      [
        id(),
        principal.businessId,
        principal.userId,
        operation,
        hash,
        JSON.stringify(saved),
      ],
    );
    return saved;
  });
}
