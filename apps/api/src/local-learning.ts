import { z } from "zod";
import type { Database } from "../../../packages/db/src/index";
import { processLearning } from "./learning-engine";
import { extractPreferences } from "./learning-provider";

/** Discover server-owned business IDs, then let each worker establish its tenant context. */
export async function processLocalLearning(
  db: Database,
  env: Record<string, string | undefined>,
  now = Date.now(),
  extract = extractPreferences,
) {
  if (!env.OPENAI_API_KEY || env.ENABLE_LEARNING !== "true") {
    return;
  }
  const businesses = z
    .array(z.object({ id: z.string().min(1) }))
    .parse((await db.query("SELECT id FROM businesses ORDER BY id")).rows);
  for (const business of businesses) {
    try {
      await processLearning(db, business.id, env, now, extract);
    } catch {
      // One damaged workspace must not prevent another business's queued work.
      console.error("learning_worker_failed");
    }
  }
}
