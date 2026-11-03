import { NoteInput } from "../../../packages/domain/src/index";
import { voiceNoteSubmission } from "../../../packages/domain/src/notes";
import { changeNote } from "./note-changes";
import { mutationKey } from "./recorded-mutation";
import { type Services, fail } from "./context";
import { readNoteFile } from "./note-files";
import { z } from "zod";

export function registerNotes(services: Services) {
  const { app, office } = services;
  app.post("/api/jobs/:id/notes", async (c) => {
    const p = c.get("principal");
    const input = NoteInput.parse(await c.req.json());
    if (input.customerId === undefined || input.contextVersion === undefined) {
      fail(
        409,
        "Refresh or update Margaret and reopen the job before saving a note.",
      );
    }
    return c.json(
      await changeNote(
        services,
        p,
        "manual-note:" + mutationKey(c.req.header("Idempotency-Key")),
        {
          ...input,
          customerId: input.customerId,
          contextVersion: input.contextVersion,
          jobId: c.req.param("id"),
          action: "add",
        },
        { jobId: c.req.param("id"), ...input },
        input.attachments ?? [],
      ),
      201,
    );
  });
  app.get("/api/jobs/:id/notes/:noteId/files/:fileId", async (c) => {
    const p = c.get("principal");
    z.object({
      id: z.string().min(1).max(200),
      noteId: z.string().min(1).max(200),
      fileId: z.uuid(),
    }).parse(c.req.param());
    const { file, bytes } = await services.scoped(p, async (tx) => {
      const job = await services.job(tx, p, c.req.param("id"), { lock: true });
      const note = z
        .object({ customer_id: z.string(), context_version: z.number() })
        .parse(
          (
            await tx.query(
              "SELECT customer_id,context_version FROM notes WHERE business_id=$1 AND job_id=$2 AND id=$3 AND status='active'",
              [p.businessId, job.id, c.req.param("noteId")],
            )
          ).rows[0] ?? fail(404, "Note not found"),
        );
      if (
        note.customer_id !== job.customer_id ||
        note.context_version !== job.context_version
      ) {
        fail(404, "Attachment not found");
      }
      return readNoteFile(
        tx,
        p.businessId,
        c.req.param("noteId"),
        c.req.param("fileId"),
      );
    });
    return c.body(bytes, 200, {
      "Content-Type": "application/octet-stream",
      "X-Content-Type-Options": "nosniff",
      "Cache-Control": "no-store",
      "Content-Disposition":
        "attachment; filename*=UTF-8''" +
        encodeURIComponent(file.name).replace(
          /['()*]/g,
          (char) => "%" + char.charCodeAt(0).toString(16).toUpperCase(),
        ),
    });
  });
  app.post("/api/voice/notes", async (c) => {
    const p = c.get("principal");
    office(p);
    const input = voiceNoteSubmission.parse(await c.req.json());
    return c.json(
      await changeNote(
        services,
        p,
        "voice-note:" + input.operation,
        input.change,
      ),
      200,
    );
  });
}
