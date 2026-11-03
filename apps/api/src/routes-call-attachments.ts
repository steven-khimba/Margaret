import {
  callAttachmentSave,
  callAttachmentAnalysisInput,
} from "../../../packages/domain/src/call-attachments";
import { type Services, fail } from "./context";
import { changeNote } from "./note-changes";
import { analyzeCallAttachment } from "./call-attachment-analysis";
import { loadCommercialDocument } from "./document-records";
import { readNoteFile } from "./note-files";
export function registerCallAttachments(s: Services) {
  s.app.post("/api/voice/attachments", async (c) => {
    const p = c.get("principal");
    s.office(p);
    const input = callAttachmentSave.parse(await c.req.json());
    return c.json(
      await changeNote(
        s,
        p,
        "call-attachments:" + input.operation,
        {
          ...input.context,
          action: "add",
          text: input.text,
          excludeLearning: input.excludeLearning,
        },
        input,
        input.files,
      ),
      201,
    );
  });
  s.app.post("/api/voice/attachments/analyze", async (c) => {
    const p = c.get("principal");
    s.office(p);
    return c.json(
      await analyzeCallAttachment(
        s,
        p,
        callAttachmentAnalysisInput.parse(await c.req.json()),
      ),
    );
  });
  s.app.get("/api/documents/:id/attachments/:fileId", async (c) => {
    const p = c.get("principal");
    s.office(p);
    const { file, bytes } = await s.scoped(p, async (tx) => {
      const document = await loadCommercialDocument(tx, p, c.req.param("id"));
      const attachment =
        document.payload.attachments?.find(
          (f) => f.fileId === c.req.param("fileId"),
        ) ?? fail(404, "Supporting file not found");
      const saved = await readNoteFile(
        tx,
        p.businessId,
        attachment.noteId,
        attachment.fileId,
      );
      if (saved.file.hash !== attachment.hash) {
        throw new Error("Supporting file fingerprint mismatch");
      }
      return saved;
    });
    return c.body(bytes, 200, {
      "Content-Type": "application/octet-stream",
      "Cache-Control": "no-store",
      "X-Content-Type-Options": "nosniff",
      "Content-Disposition":
        "attachment; filename*=UTF-8''" +
        encodeURIComponent(file.name).replace(
          /['()*]/g,
          (char) => "%" + char.charCodeAt(0).toString(16).toUpperCase(),
        ),
    });
  });
}
