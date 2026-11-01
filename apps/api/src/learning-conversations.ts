import { z } from "zod";
import type { Database } from "../../../packages/db/src/index";
import type { Principal } from "../../../packages/domain/src/index";
import { fail } from "./http-error";
import type { MemoryScope } from "./learning-context";
export const conversationRecord = z.object({
  id: z.string(),
  scope_id: z.string(),
  scope_generation: z.number(),
  owner_id: z.string(),
  excluded: z.number(),
  complete: z.number(),
  channel: z.string(),
  version: z.number(),
});
export async function conversation(
  tx: Database,
  p: Principal,
  scope: MemoryScope,
  input: { id?: string; excluded: boolean; channel?: "text" | "voice" },
) {
  if (input.id) {
    const c = conversationRecord.parse(
      (
        await tx.query(
          "SELECT * FROM conversations WHERE business_id=$1 AND id=$2",
          [p.businessId, input.id],
        )
      ).rows[0] ?? fail(404, "Conversation not found"),
    );
    if (
      c.owner_id !== p.userId ||
      c.scope_id !== scope.id ||
      c.scope_generation !== scope.generation ||
      c.channel !== (input.channel ?? "text")
    ) {
      fail(409, "Start a separate conversation for this customer or job");
    }
    if (input.excluded && !c.excluded) {
      await tx.query(
        "UPDATE conversations SET excluded=1,version=version+1 WHERE business_id=$1 AND id=$2",
        [p.businessId, c.id],
      );
      await tx.query(
        "DELETE FROM learning_sources WHERE business_id=$1 AND conversation_id=$2",
        [p.businessId, c.id],
      );
      return { ...c, excluded: 1 };
    }
    return c;
  }
  const id = crypto.randomUUID();
  const c = {
    id,
    scope_id: scope.id,
    scope_generation: scope.generation,
    owner_id: p.userId,
    excluded: input.excluded ? 1 : 0,
    complete: input.channel === "voice" ? 0 : 1,
    channel: input.channel ?? "text",
    version: 1,
  };
  await tx.query(
    "INSERT INTO conversations(id,business_id,owner_id,scope_id,scope_generation,channel,excluded,complete) VALUES($1,$2,$3,$4,$5,$6,$7,$8)",
    [
      id,
      p.businessId,
      p.userId,
      scope.id,
      scope.generation,
      c.channel,
      c.excluded,
      c.complete,
    ],
  );
  return c;
}
export async function addConversationItem(
  tx: Database,
  businessId: string,
  conversationId: string,
  event: string,
  speaker: "owner" | "assistant",
  body: string,
) {
  await tx.query(
    "INSERT INTO conversation_items(id,business_id,conversation_id,event_key,speaker,body) VALUES($1,$2,$3,$4,$5,$6) ON CONFLICT DO NOTHING",
    [crypto.randomUUID(), businessId, conversationId, event, speaker, body],
  );
}
