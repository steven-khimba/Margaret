import { z } from "zod";
import { noteFile } from "./note-attachments";

export const noteRecord = z
  .object({
    id: z.string(),
    body: z.string(),
    version: z.number().int().positive().default(1),
    status: z.enum(["active", "archived"]).default("active"),
    created_at: z.string(),
    attachments: z.array(noteFile).max(5).optional(),
  })
  .passthrough();
const context = {
  jobId: z.string().min(1).max(200),
  customerId: z.string().min(1).max(200),
  contextVersion: z.number().int().positive(),
};
export const noteChange = z.discriminatedUnion("action", [
  z
    .object({
      ...context,
      action: z.literal("add"),
      text: z.string().trim().min(1).max(10000),
      excludeLearning: z.boolean().default(false),
    })
    .strict(),
  z
    .object({
      ...context,
      action: z.literal("update"),
      noteId: z.string().min(1).max(200),
      version: z.number().int().positive(),
      text: z.string().trim().min(1).max(10000),
      excludeLearning: z.boolean().default(false),
    })
    .strict(),
  z
    .object({
      ...context,
      action: z.literal("archive"),
      noteId: z.string().min(1).max(200),
      version: z.number().int().positive(),
    })
    .strict(),
]);
export const voiceNoteSubmission = z
  .object({
    operation: z.uuid(),
    confirmed: z.literal(true),
    change: noteChange,
  })
  .strict();
