import { z } from "zod";

export const noteFileLimit = 5 * 1024 * 1024;
export const noteFileName = z
  .string()
  .trim()
  .min(1)
  .max(160)
  .refine(
    (name) =>
      [...name].every(
        (char) =>
          (char.codePointAt(0) ?? 0) >= 32 &&
          !(
            (char.codePointAt(0) ?? 0) >= 0xd800 &&
            (char.codePointAt(0) ?? 0) <= 0xdfff
          ) &&
          char.charCodeAt(0) !== 127 &&
          !"/\\".includes(char),
      ) &&
      name !== "." &&
      name !== "..",
  );
export const noteFile = z
  .object({
    id: z.uuid(),
    name: noteFileName,
    contentType: z.string().min(1).max(100),
    byteCount: z.number().int().positive().max(noteFileLimit),
    hash: z.string().regex(/^[a-f0-9]{64}$/),
  })
  .strict();
export const noteFileInput = noteFile
  .omit({ hash: true })
  .extend({
    dataBase64: z
      .string()
      .min(4)
      .max(4 * Math.ceil(noteFileLimit / 3))
      .regex(/^[A-Za-z0-9+/]*={0,2}$/)
      .refine((value) => value.length % 4 === 0),
  })
  .strict();
export const noteFilesInput = z
  .array(noteFileInput)
  .max(5)
  .refine(
    (files) =>
      files.reduce((total, file) => total + file.byteCount, 0) <=
        noteFileLimit &&
      new Set(files.map((file) => file.id)).size === files.length,
    "Choose up to five files, totalling at most 5 MB.",
  );
