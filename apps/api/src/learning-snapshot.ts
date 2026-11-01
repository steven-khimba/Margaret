import type { Database } from "../../../packages/db/src/index";
import type { Principal } from "../../../packages/domain/src/index";
import type { LearningContext } from "../../../packages/domain/src/learning";
import { resolveScope, type MemoryScope } from "./learning-context";
import { fail } from "./http-error";
export async function assertSnapshot(
  tx: Database,
  p: Principal,
  context: LearningContext,
  scope: MemoryScope,
  memories: { id: string; version: number }[],
) {
  const current = await resolveScope(tx, p, context);
  if (current.id !== scope.id || current.generation !== scope.generation) {
    fail(409, "The customer context changed. Start a separate conversation.");
  }
  for (const memory of memories) {
    const row = (
      await tx.query(
        "SELECT version,status FROM memories WHERE business_id=$1 AND id=$2",
        [p.businessId, memory.id],
      )
    ).rows[0];
    if (
      row?.version !== memory.version ||
      !["confirmed", "learned"].includes(String(row.status))
    ) {
      fail(
        409,
        "A memory changed while this response was prepared. Ask again.",
      );
    }
  }
}
