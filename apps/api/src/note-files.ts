import { z } from "zod";
import type { noteFileInput } from "../../../packages/domain/src/note-attachments";
import {
  noteFile,
  noteFileLimit,
} from "../../../packages/domain/src/note-attachments";
import type { Database } from "../../../packages/db/src/index";
import type { Principal } from "../../../packages/domain/src/index";
import { base64Bytes, bytesBase64, bytesHash } from "./document-records";
import { fail, id } from "./context";

const storedFile = z.object({
  id: z.uuid(),
  note_id: z.string(),
  name: noteFile.shape.name,
  content_type: noteFile.shape.contentType,
  byte_count: noteFile.shape.byteCount,
  content_hash: noteFile.shape.hash,
});
function metadata(raw: unknown) {
  const file = storedFile.parse(raw);
  return noteFile.parse({
    id: file.id,
    name: file.name,
    contentType: file.content_type,
    byteCount: file.byte_count,
    hash: file.content_hash,
  });
}
export async function saveNoteFiles(
  tx: Database,
  p: Principal,
  noteId: string,
  files: z.infer<typeof noteFileInput>[],
) {
  const saved: z.infer<typeof noteFile>[] = [];
  for (const [index, file] of files.entries()) {
    const bytes = base64Bytes(file.dataBase64);
    if (
      bytes.length !== file.byteCount ||
      file.dataBase64.length !== 4 * Math.ceil(bytes.length / 3) ||
      bytesBase64(bytes.subarray(bytes.length - (bytes.length % 3 || 3))) !==
        file.dataBase64.slice(-4)
    ) {
      fail(400, "The attached file could not be verified");
    }
    const hash = await bytesHash(bytes);
    const fileId = id();
    await tx.query(
      "INSERT INTO note_files(id,business_id,note_id,position,name,content_type,byte_count,content_hash) VALUES($1,$2,$3,$4,$5,$6,$7,$8)",
      [
        fileId,
        p.businessId,
        noteId,
        index,
        file.name,
        file.contentType,
        file.byteCount,
        hash,
      ],
    );
    for (
      let offset = 0, position = 0;
      offset < bytes.length;
      offset += 512 * 1024, position++
    ) {
      await tx.query(
        "INSERT INTO note_file_chunks(business_id,file_id,position,data_base64) VALUES($1,$2,$3,$4)",
        [
          p.businessId,
          fileId,
          position,
          bytesBase64(bytes.subarray(offset, offset + 512 * 1024)),
        ],
      );
    }
    saved.push(
      noteFile.parse({
        id: fileId,
        name: file.name,
        contentType: file.contentType,
        byteCount: file.byteCount,
        hash,
      }),
    );
  }
  return saved;
}
export async function filesForNote(
  tx: Database,
  businessId: string,
  noteId: string,
) {
  return (
    await tx.query(
      "SELECT * FROM note_files WHERE business_id=$1 AND note_id=$2 ORDER BY position,id",
      [businessId, noteId],
    )
  ).rows.map(metadata);
}
export async function notesWithFiles(
  tx: Database,
  businessId: string,
  notes: Record<string, unknown>[],
) {
  return Promise.all(
    notes.map(async (note) => ({
      ...note,
      attachments: await filesForNote(
        tx,
        businessId,
        z.string().parse(note.id),
      ),
    })),
  );
}
export async function readNoteFile(
  tx: Database,
  businessId: string,
  noteId: string,
  fileId: string,
) {
  const file = metadata(
    (
      await tx.query(
        "SELECT * FROM note_files WHERE business_id=$1 AND note_id=$2 AND id=$3",
        [businessId, noteId, fileId],
      )
    ).rows[0] ?? fail(404, "Attachment not found"),
  );
  const chunks = (
    await tx.query(
      "SELECT position,data_base64 FROM note_file_chunks WHERE business_id=$1 AND file_id=$2 ORDER BY position",
      [businessId, fileId],
    )
  ).rows;
  const bytes = new Uint8Array(file.byteCount);
  let offset = 0;
  for (const [position, raw] of chunks.entries()) {
    const chunk = z
      .object({
        position: z.literal(position),
        data_base64: z.string().max(700000),
      })
      .parse(raw);
    const data = base64Bytes(chunk.data_base64);
    if (
      offset + data.length > noteFileLimit ||
      offset + data.length > bytes.length
    ) {
      throw new Error("Attachment size mismatch");
    }
    bytes.set(data, offset);
    offset += data.length;
  }
  if (offset !== file.byteCount || (await bytesHash(bytes)) !== file.hash) {
    throw new Error("Attachment fingerprint mismatch");
  }
  return { file, bytes };
}
