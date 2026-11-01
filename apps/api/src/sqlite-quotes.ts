import { z } from "zod";
import type { Database } from "../../../packages/db/src/index";

// This is the SQLite equivalent of the narrow Postgres public-quote functions.
// The token only authorizes these two operations, never workspace membership.
export async function publicQuote(db: Database, token: string) {
  return db.query(
    "SELECT q.id,q.version,q.lines,q.terms,q.total,q.currency,q.status FROM quotes q JOIN jobs j ON j.id=q.job_id AND j.business_id=q.business_id JOIN quote_access_tokens t ON t.quote_id=q.id AND t.business_id=q.business_id WHERE t.token_hash=$1 AND q.token_hash=$1 AND j.published_quote_id=q.id AND j.status<>'cancelled' AND q.expires_at>now() AND q.status IN ('approved','accepted')",
    [token],
  );
}

const candidate = z.object({
  id: z.string(),
  job_id: z.string(),
  business_id: z.string(),
  status: z.string(),
  job_status: z.string(),
  published_quote_id: z.string().nullable(),
  expires_at: z.string().nullable(),
});
export async function acceptQuote(db: Database, token: string, signer: string) {
  return db.transaction(async (tx) => {
    const found = (
      await tx.query(
        "SELECT q.id,q.job_id,q.business_id,q.status,q.expires_at,j.status AS job_status,j.published_quote_id FROM quotes q JOIN jobs j ON j.id=q.job_id AND j.business_id=q.business_id JOIN quote_access_tokens t ON t.quote_id=q.id AND t.business_id=q.business_id WHERE t.token_hash=$1 AND q.token_hash=$1",
        [token],
      )
    ).rows[0];
    const no = { rows: [{ accepted: false }] };
    if (!found) {
      return no;
    }
    const q = candidate.parse(found);
    if (
      q.job_status === "cancelled" ||
      q.published_quote_id !== q.id ||
      !q.expires_at ||
      Date.parse(q.expires_at) <= Date.now()
    ) {
      return no;
    }
    if (
      q.status === "accepted" &&
      ["accepted", "in_progress", "completed"].includes(q.job_status)
    ) {
      return { rows: [{ accepted: true }] };
    }
    if (q.status !== "approved" || q.job_status !== "quoted") {
      return no;
    }
    await tx.query(
      "UPDATE jobs SET status='accepted',version=version+1 WHERE id=$1 AND business_id=$2",
      [q.job_id, q.business_id],
    );
    await tx.query(
      "UPDATE quotes SET status='accepted',accepted_name=$1,accepted_at=now() WHERE id=$2 AND business_id=$3",
      [signer, q.id, q.business_id],
    );
    await tx.query(
      "INSERT INTO audit(id,business_id,actor_id,kind,entity_id) VALUES($1,$2,'quote_recipient','quote.accepted',$3)",
      [crypto.randomUUID(), q.business_id, q.id],
    );
    return { rows: [{ accepted: true }] };
  });
}
