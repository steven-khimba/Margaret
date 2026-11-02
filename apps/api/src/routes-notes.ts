import { NoteInput } from "../../../packages/domain/src/index";
import { voiceNoteSubmission } from "../../../packages/domain/src/notes";
import { changeNote } from "./note-changes";
import { mutationKey } from "./recorded-mutation";
import { type Services, fail } from "./context";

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
      ),
      201,
    );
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
