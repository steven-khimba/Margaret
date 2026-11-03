import { useState, useEffect, useRef } from "react";
import type { z } from "zod";
import type { noteFile } from "../../../packages/domain/src/note-attachments";
import { downloadNoteFile } from "./client";
export function NoteFiles({
  jobId,
  noteId,
  files,
}: {
  jobId: string;
  noteId: string;
  files: z.infer<typeof noteFile>[];
}) {
  const [busy, setBusy] = useState(false),
    [error, setError] = useState("");
  const controller = useRef<AbortController | null>(null);
  useEffect(() => () => controller.current?.abort(), []);
  return (
    <div>
      {files.map((file) => (
        <button
          type="button"
          className="secondary"
          disabled={busy}
          key={file.id}
          onClick={() => {
            setBusy(true);
            setError("");
            controller.current = new AbortController();
            void downloadNoteFile(
              jobId,
              noteId,
              file,
              controller.current.signal,
            )
              .catch(() =>
                setError("This attachment couldn’t be opened. Try again."),
              )
              .finally(() => setBusy(false));
          }}
        >
          {file.name}
        </button>
      ))}
      {error && <p role="alert">{error}</p>}
    </div>
  );
}
