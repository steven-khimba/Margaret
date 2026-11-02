import { z } from "zod";
import type { Database } from "../../../packages/db/src/index";
import type { Principal } from "../../../packages/domain/src/index";
import { fail } from "./http-error";
import { resolveScope, type MemoryScope } from "./learning-context";
import { learningSettings, recordSource } from "./learning-sources";
import { type LearningContext } from "../../../packages/domain/src/learning";

export async function reserveVoiceLearning(
  tx: Database,
  p: Principal,
  scope: MemoryScope,
  operation: string,
  excluded: boolean,
  retainTranscript = false,
) {
  const settings = await learningSettings(tx, p.businessId);
  const excludedFlag = Number(
    excluded || p.role !== "owner" || (!settings.enabled && !retainTranscript),
  );
  const previous = (
    await tx.query(
      "SELECT owner_id,scope_id,scope_generation,excluded FROM conversations WHERE business_id=$1 AND id=$2",
      [p.businessId, operation],
    )
  ).rows[0];
  if (previous) {
    if (
      previous.owner_id !== p.userId ||
      previous.scope_id !== scope.id ||
      previous.scope_generation !== scope.generation ||
      previous.excluded !== excludedFlag
    ) {
      fail(409, "This call reference belongs to a different customer context");
    }
    return;
  }
  await tx.query(
    "INSERT INTO conversations(id,business_id,owner_id,scope_id,scope_generation,channel,excluded,complete) VALUES($1,$2,$3,$4,$5,'voice',$6,0)",
    [
      operation,
      p.businessId,
      p.userId,
      scope.id,
      scope.generation,
      excludedFlag,
    ],
  );
}
const deltaSchema = z.object({
  type: z.enum([
    "session.input_transcript.delta",
    "session.output_transcript.delta",
  ]),
  event_id: z.string().min(1).max(256),
  delta: z.string().max(16000),
  start_ms: z.number().int().nonnegative(),
  end_ms: z.number().int().nonnegative(),
});
export class VoiceTranscript {
  private tail: Promise<void> = Promise.resolve();
  private complete = false;
  private broken = false;
  private count = 0;
  constructor(
    private readonly db: Database,
    private readonly businessId: string,
    private readonly userId: string,
    private readonly operation: string,
  ) {}
  receive(raw: unknown): Promise<void> {
    const next = this.tail.then(() => this.handle(raw));
    this.tail = next.catch(() => {
      this.broken = true;
    });
    return next;
  }
  async disconnect() {
    await this.tail;
    if (!this.complete) {
      this.broken = true;
    }
  }
  private async handle(raw: unknown) {
    const type = z.object({ type: z.string() }).parse(raw).type;
    if (type === "session.closed") {
      if (this.complete || this.broken) {
        return;
      }
      await this.finalise();
      this.complete = true;
      return;
    }
    if (
      ![
        "session.input_transcript.delta",
        "session.output_transcript.delta",
      ].includes(type)
    ) {
      return;
    }
    if (this.complete) {
      this.broken = true;
      return;
    }
    const event = deltaSchema.parse(raw);
    if (
      event.end_ms < event.start_ms ||
      event.end_ms > 660000 ||
      ++this.count > 2000
    ) {
      this.broken = true;
      return;
    }
    await this.db.transaction(async (tx) => {
      await tx.query("SELECT set_config('app.business_id',$1,true)", [
        this.businessId,
      ]);
      if (
        !(
          await tx.query(
            "SELECT id FROM conversations WHERE business_id=$1 AND id=$2",
            [this.businessId, this.operation],
          )
        ).rows.length
      ) {
        return;
      }
      await tx.query(
        "INSERT INTO conversation_items(id,business_id,conversation_id,event_key,speaker,body,start_ms,end_ms) VALUES($1,$2,$3,$4,$5,$6,$7,$8) ON CONFLICT DO NOTHING",
        [
          crypto.randomUUID(),
          this.businessId,
          this.operation,
          event.event_id,
          event.type === "session.input_transcript.delta"
            ? "owner"
            : "assistant",
          event.delta,
          event.start_ms,
          event.end_ms,
        ],
      );
    });
  }
  private async finalise() {
    await this.db.transaction(async (tx) => {
      await tx.query("SELECT set_config('app.business_id',$1,true)", [
        this.businessId,
      ]);
      const raw = (
        await tx.query(
          "SELECT c.*,s.customer_id,s.job_id,s.generation AS current_generation FROM conversations c JOIN learning_scopes s ON s.business_id=c.business_id AND s.id=c.scope_id WHERE c.business_id=$1 AND c.id=$2",
          [this.businessId, this.operation],
        )
      ).rows[0];
      if (!raw) {
        return;
      }
      const chat = z
        .object({
          owner_id: z.string(),
          scope_id: z.string(),
          scope_generation: z.number(),
          current_generation: z.number(),
          customer_id: z.string().nullable(),
          job_id: z.string().nullable(),
          excluded: z.number(),
        })
        .parse(raw);
      if (
        chat.owner_id !== this.userId ||
        chat.scope_generation !== chat.current_generation
      ) {
        return;
      }
      const p: Principal = {
        businessId: this.businessId,
        userId: this.userId,
        role: "owner",
      };
      const input: LearningContext = chat.job_id
        ? { jobId: chat.job_id }
        : chat.customer_id
          ? { customerId: chat.customer_id }
          : {};
      const scope = await resolveScope(tx, p, input);
      if (
        scope.id !== chat.scope_id ||
        scope.generation !== chat.scope_generation
      ) {
        return;
      }
      const fragments = z
        .array(z.object({ body: z.string() }))
        .parse(
          (
            await tx.query(
              "SELECT body FROM conversation_items WHERE business_id=$1 AND conversation_id=$2 AND speaker='owner' ORDER BY start_ms,end_ms,created_at,id",
              [this.businessId, this.operation],
            )
          ).rows,
        );
      const body = fragments.map((f) => f.body).join("");
      await tx.query(
        "UPDATE conversations SET complete=1 WHERE business_id=$1 AND id=$2",
        [this.businessId, this.operation],
      );
      if (body.length > 16000) {
        return;
      }
      await recordSource(tx, p, scope, {
        key: "voice:" + this.operation,
        group: "conversation:" + this.operation,
        body,
        conversationId: this.operation,
        excluded: !!chat.excluded,
      });
    });
  }
}
