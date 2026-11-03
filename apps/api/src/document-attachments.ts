import { z } from "zod";
import type { Database } from "../../../packages/db/src/index";
import type { Principal } from "../../../packages/domain/src/index";
import type {
  documentAttachmentInput,
  documentContext,
} from "../../../packages/domain/src/documents";
import { documentAttachment } from "../../../packages/domain/src/documents";
import { readNoteFile } from "./note-files";
import { fail } from "./context";
export async function resolveDocumentAttachments(
  tx: Database,
  p: Principal,
  context: z.infer<typeof documentContext>,
  inputs: z.infer<typeof documentAttachmentInput>[],
) {
  if (new Set(inputs.map((f) => f.fileId)).size !== inputs.length) {
    fail(400, "Choose each supporting file once");
  }
  const files = [];
  for (const input of inputs) {
    const note = z
      .object({ customer_id: z.string(), context_version: z.number() })
      .parse(
        (
          await tx.query(
            "SELECT customer_id,context_version FROM notes WHERE business_id=$1 AND job_id=$2 AND id=$3",
            [p.businessId, context.jobId, input.noteId],
          )
        ).rows[0] ?? fail(404, "Supporting file not found"),
      );
    if (
      note.customer_id !== context.customerId ||
      note.context_version !== context.contextVersion
    ) {
      fail(409, "A supporting file belongs to another customer context");
    }
    const { file } = await readNoteFile(
      tx,
      p.businessId,
      input.noteId,
      input.fileId,
    );
    files.push(
      documentAttachment.parse({
        ...input,
        name: file.name,
        contentType: file.contentType,
        byteCount: file.byteCount,
        hash: file.hash,
      }),
    );
  }
  return files;
}
