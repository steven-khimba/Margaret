import { z } from "zod";
import type { noteChange } from "../../../packages/domain/src/notes";
import { noteRecord } from "../../../packages/domain/src/notes";
import type { Principal } from "../../../packages/domain/src/index";
import type { Database } from "../../../packages/db/src/index";
import { type Services, id, fail } from "./context";
import { recordedMutation } from "./recorded-mutation";
import { sourceForJob } from "./learning-sources";
import { filesForNote, saveNoteFiles } from "./note-files";
import type { noteFileInput } from "../../../packages/domain/src/note-attachments";

const storedNoteRecord = noteRecord.extend({
  created_at: z
    .union([z.string(), z.date()])
    .transform((value) =>
      value instanceof Date ? value.toISOString() : value,
    ),
});

/** Changed source text must not keep supplying obsolete learned preferences. */
async function withdrawSource(tx: Database, p: Principal, noteId: string) {
  const key = "note:" + noteId;
  await tx.query(
    "UPDATE memories SET status='review',version=version+1 WHERE business_id=$1 AND status='learned' AND id IN (SELECT e.memory_id FROM learning_evidence e JOIN learning_sources s ON s.id=e.source_id AND s.business_id=e.business_id WHERE s.business_id=$1 AND s.source_key=$2)",
    [p.businessId, key],
  );
  await tx.query(
    "DELETE FROM learning_sources WHERE business_id=$1 AND source_key=$2",
    [p.businessId, key],
  );
}

export async function changeNote(
  services: Services,
  p: Principal,
  operation: string,
  input: z.infer<typeof noteChange>,
  receiptInput: unknown = input,
  files: z.infer<typeof noteFileInput>[] = [],
) {
  return recordedMutation(
    services,
    p,
    operation,
    receiptInput,
    noteRecord,
    async (tx) => {
      let saved: z.infer<typeof noteRecord>;
      if (input.action === "add") {
        saved = storedNoteRecord.parse(
          (
            await tx.query(
              "INSERT INTO notes(id,business_id,job_id,author_id,body,customer_id,context_version) VALUES($1,$2,$3,$4,$5,$6,$7) RETURNING *",
              [
                id(),
                p.businessId,
                input.jobId,
                p.userId,
                input.text,
                input.customerId,
                input.contextVersion,
              ],
            )
          ).rows[0],
        );
      } else {
        const result = await tx.query(
          "UPDATE notes SET body=coalesce($1,body),status=$2,version=version+1 WHERE business_id=$3 AND job_id=$4 AND customer_id=$5 AND context_version=$6 AND id=$7 AND version=$8 AND status='active' RETURNING *",
          [
            input.action === "update" ? input.text : null,
            input.action === "archive" ? "archived" : "active",
            p.businessId,
            input.jobId,
            input.customerId,
            input.contextVersion,
            input.noteId,
            input.version,
          ],
        );
        if (!result.rows.length) {
          fail(
            409,
            "This note changed or is unavailable. Reopen the note before trying again.",
          );
        }
        saved = storedNoteRecord.parse(result.rows[0]);
        await withdrawSource(tx, p, saved.id);
      }
      if (input.action === "add" && files.length) {
        saved.attachments = await saveNoteFiles(tx, p, saved.id, files);
      } else {
        saved.attachments = await filesForNote(tx, p.businessId, saved.id);
      }
      if (input.action !== "archive" && input.text.trim()) {
        await sourceForJob(
          tx,
          p,
          input.jobId,
          "note:" + saved.id,
          input.text,
          input.excludeLearning,
        );
      }
      await services.audit(
        tx,
        p,
        input.action === "add"
          ? "note.created"
          : input.action === "update"
            ? "note.updated"
            : "note.archived",
        saved.id,
      );
      return saved;
    },
    async (tx) => {
      const job = await services.job(tx, p, input.jobId, { lock: true });
      if (
        job.customer_id !== input.customerId ||
        job.context_version !== input.contextVersion
      ) {
        fail(
          409,
          "This job's customer changed. Reopen the job before saving a note.",
        );
      }
    },
  );
}
