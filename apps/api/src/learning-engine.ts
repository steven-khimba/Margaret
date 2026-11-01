import { z } from "zod";
import type { Database } from "../../../packages/db/src/index";
import {
  automaticPreference,
  preferenceBody,
  type Candidate,
} from "../../../packages/domain/src/learning";
import { owner } from "./learning-context";
import { digest } from "./providers";
import { extractPreferences } from "./learning-provider";

const sourceSchema = z.object({
  id: z.string(),
  business_id: z.string(),
  owner_id: z.string(),
  scope_id: z.string(),
  scope_generation: z.number(),
  body: z.string(),
  version: z.number(),
  group_key: z.string(),
});
type Source = z.infer<typeof sourceSchema>;
async function applyCandidate(
  tx: Database,
  source: Source,
  c: Candidate,
  activate: boolean,
) {
  if (!source.body.includes(c.evidence)) {
    return;
  }
  if (
    (
      await tx.query(
        "SELECT 1 FROM memory_suppressions WHERE business_id=$1 AND scope_id=$2 AND category=$3 AND value=$4",
        [
          source.business_id,
          source.scope_id,
          c.category,
          await digest(c.value),
        ],
      )
    ).rows.length
  ) {
    return;
  }
  const matches = z
    .array(
      z.object({
        id: z.string(),
        status: z.string(),
        value: z.string(),
        version: z.number(),
      }),
    )
    .parse(
      (
        await tx.query(
          "SELECT id,status,value,version FROM memories WHERE business_id=$1 AND scope_id=$2 AND (category=$3 OR (category='other' AND kind='preference' AND status='confirmed')) AND status IN ('confirmed','learned','review')",
          [source.business_id, source.scope_id, c.category],
        )
      ).rows,
    );
  const same = matches.find((m) => m.value === c.value);
  const conflicts =
    c.category === "other"
      ? []
      : matches.filter((m) => m.value !== c.value && m.status !== "review");
  const memoryId = same?.id ?? crypto.randomUUID();
  if (!same) {
    await tx.query(
      "INSERT INTO memories(id,business_id,kind,body,source,confirmed_by,scope_id,status,category,value) VALUES($1,$2,'preference',$3,'automatic',$4,$5,'review',$6,$7)",
      [
        memoryId,
        source.business_id,
        preferenceBody(c),
        source.owner_id,
        source.scope_id,
        c.category,
        c.value,
      ],
    );
  }
  await tx.query(
    "INSERT INTO learning_evidence(business_id,memory_id,source_id,group_key,explicit) VALUES($1,$2,$3,$4,$5) ON CONFLICT DO NOTHING",
    [
      source.business_id,
      memoryId,
      source.id,
      source.group_key,
      c.explicit ? 1 : 0,
    ],
  );
  const evidence = z
    .object({ count: z.number(), explicit: z.number() })
    .parse(
      (
        await tx.query(
          "SELECT count(DISTINCT group_key)::integer AS count,coalesce(max(explicit),0)::integer AS explicit FROM learning_evidence WHERE business_id=$1 AND memory_id=$2",
          [source.business_id, memoryId],
        )
      ).rows[0],
    );
  const mayReplace =
    c.explicit &&
    c.correction &&
    conflicts.every((m) => m.status === "learned");
  const active =
    activate &&
    automaticPreference(c) &&
    (evidence.explicit > 0 || evidence.count >= 3) &&
    (!conflicts.length || mayReplace);
  if (active && mayReplace) {
    for (const previous of conflicts) {
      await tx.query(
        "UPDATE memories SET status='superseded',version=version+1 WHERE business_id=$1 AND id=$2",
        [source.business_id, previous.id],
      );
    }
  }
  if (same?.status !== "confirmed") {
    await tx.query(
      "UPDATE memories SET status=$1,evidence_count=$2,version=version+1 WHERE business_id=$3 AND id=$4",
      [
        active ? "learned" : same?.status === "learned" ? "learned" : "review",
        evidence.count,
        source.business_id,
        memoryId,
      ],
    );
  }
  await tx.query(
    "INSERT INTO audit(id,business_id,actor_id,kind,entity_id,detail) VALUES($1,$2,'system:learning',$3,$4,$5)",
    [
      crypto.randomUUID(),
      source.business_id,
      active ? "memory.learned" : "memory.suggested",
      memoryId,
      JSON.stringify({
        sourceId: source.id,
        scopeId: source.scope_id,
        evidenceCount: evidence.count,
      }),
    ],
  );
}
export async function processLearning(
  db: Database,
  businessId: string,
  env: Record<string, string | undefined>,
  now = Date.now(),
  extract = extractPreferences,
  wake?: (when: number) => Promise<void>,
) {
  if (!env.OPENAI_API_KEY || env.ENABLE_LEARNING !== "true") {
    return;
  }
  const stamp = new Date(now).toISOString();
  const reserved = await db.transaction(async (tx) => {
    await tx.query("SELECT set_config('app.business_id',$1,true)", [
      businessId,
    ]);
    await tx.query("SELECT id FROM businesses WHERE id=$1 FOR UPDATE", [
      businessId,
    ]);
    await tx.query(
      "UPDATE learning_jobs SET state='failed' WHERE business_id=$1 AND state='running' AND attempts>=3 AND lease_until<=$2",
      [businessId, stamp],
    );
    const raw = (
      await tx.query(
        "SELECT * FROM learning_jobs WHERE business_id=$1 AND attempts<3 AND ((state='pending' AND due_at<=$2) OR (state='running' AND lease_until<=$2)) ORDER BY due_at LIMIT 1 FOR UPDATE",
        [businessId, stamp],
      )
    ).rows[0];
    if (!raw) {
      return;
    }
    const job = z
      .object({
        id: z.string(),
        source_id: z.string(),
        source_version: z.number(),
        settings_generation: z.number(),
        attempts: z.number(),
      })
      .parse(raw);
    const settings = z
      .object({ enabled: z.number(), generation: z.number() })
      .parse(
        (
          await tx.query(
            "SELECT enabled,generation FROM learning_settings WHERE business_id=$1",
            [businessId],
          )
        ).rows[0],
      );
    const source = sourceSchema.parse(
      (
        await tx.query(
          "SELECT * FROM learning_sources WHERE business_id=$1 AND id=$2",
          [businessId, job.source_id],
        )
      ).rows[0],
    );
    const currentScope = (
      await tx.query(
        "SELECT generation FROM learning_scopes WHERE business_id=$1 AND id=$2",
        [businessId, source.scope_id],
      )
    ).rows[0];
    if (
      !settings.enabled ||
      settings.generation !== job.settings_generation ||
      source.version !== job.source_version ||
      currentScope?.generation !== source.scope_generation ||
      !(await owner(tx, { businessId, userId: source.owner_id }))
    ) {
      await tx.query(
        "UPDATE learning_jobs SET state='cancelled' WHERE business_id=$1 AND id=$2",
        [businessId, job.id],
      );
      return;
    }
    const cap = z.coerce
      .number()
      .int()
      .positive()
      .parse(env.LEARNING_TASK_CAP || 100);
    const month = stamp.slice(0, 7);
    const used = z
      .number()
      .parse(
        (
          await tx.query(
            "SELECT count(*)::integer AS count FROM learning_usage WHERE business_id=$1 AND month=$2",
            [businessId, month],
          )
        ).rows[0]?.count,
      );
    if (used >= cap) {
      const next = new Date(
        Date.UTC(Number(stamp.slice(0, 4)), Number(stamp.slice(5, 7)), 1),
      ).toISOString();
      await tx.query(
        "UPDATE learning_jobs SET state='pending',due_at=$1 WHERE business_id=$2 AND id=$3",
        [next, businessId, job.id],
      );
      return;
    }
    const attempt = crypto.randomUUID();
    await tx.query(
      "INSERT INTO learning_usage(business_id,month,attempt_id) VALUES($1,$2,$3)",
      [businessId, month, attempt],
    );
    const lease = new Date(now + 60000).toISOString();
    await tx.query(
      "UPDATE learning_jobs SET state='running',attempts=attempts+1,lease_until=$1 WHERE business_id=$2 AND id=$3",
      [lease, businessId, job.id],
    );
    return { job, source, lease };
  });
  if (!reserved) {
    return;
  }
  await wake?.(now + 60000);
  let candidates: Candidate[] | undefined;
  try {
    candidates = await extract(
      env,
      reserved.source.body,
      reserved.source.scope_id,
    );
  } catch {
    /* Retry through the durable lease; never log source content. */
  }
  await db.transaction(async (tx) => {
    await tx.query("SELECT set_config('app.business_id',$1,true)", [
      businessId,
    ]);
    const current = (
      await tx.query(
        "SELECT state,lease_until FROM learning_jobs WHERE business_id=$1 AND id=$2 FOR UPDATE",
        [businessId, reserved.job.id],
      )
    ).rows[0];
    if (
      current?.state !== "running" ||
      current.lease_until !== reserved.lease
    ) {
      return;
    }
    const settings = (
      await tx.query(
        "SELECT enabled,generation FROM learning_settings WHERE business_id=$1",
        [businessId],
      )
    ).rows[0];
    const source = (
      await tx.query(
        "SELECT version,scope_generation FROM learning_sources WHERE business_id=$1 AND id=$2",
        [businessId, reserved.source.id],
      )
    ).rows[0];
    const scope = (
      await tx.query(
        "SELECT generation FROM learning_scopes WHERE business_id=$1 AND id=$2",
        [businessId, reserved.source.scope_id],
      )
    ).rows[0];
    if (
      !settings?.enabled ||
      settings.generation !== reserved.job.settings_generation ||
      source?.version !== reserved.job.source_version ||
      scope?.generation !== source.scope_generation ||
      !(await owner(tx, { businessId, userId: reserved.source.owner_id }))
    ) {
      await tx.query(
        "UPDATE learning_jobs SET state='cancelled' WHERE business_id=$1 AND id=$2",
        [businessId, reserved.job.id],
      );
      return;
    }
    if (candidates) {
      for (const candidate of candidates) {
        await applyCandidate(
          tx,
          reserved.source,
          candidate,
          env.LEARNING_MODE === "automatic",
        );
      }
    }
    await tx.query(
      "UPDATE learning_jobs SET state=$1,due_at=$2 WHERE business_id=$3 AND id=$4",
      [
        candidates ? "done" : reserved.job.attempts >= 2 ? "failed" : "pending",
        new Date(now + 60000).toISOString(),
        businessId,
        reserved.job.id,
      ],
    );
  });
}
