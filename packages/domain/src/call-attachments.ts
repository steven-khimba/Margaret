import { z } from "zod";
import { noteFilesInput } from "./note-attachments";
export const callAttachmentContext = z
  .object({
    jobId: z.string().min(1).max(200),
    customerId: z.string().min(1).max(200),
    contextVersion: z.number().int().positive(),
  })
  .strict();
export const callAttachmentSave = z
  .object({
    operation: z.uuid(),
    confirmed: z.literal(true),
    context: callAttachmentContext,
    text: z.string().trim().max(10000),
    excludeLearning: z.boolean(),
    files: noteFilesInput.refine((files) => files.length > 0),
  })
  .strict();
export const callAttachmentAnalysisInput = z
  .object({
    operation: z.uuid(),
    context: callAttachmentContext,
    noteId: z.string().min(1).max(200),
  })
  .strict();
export const callAttachmentAnalysis = z
  .object({
    status: z.enum(["ready", "unavailable", "pending"]),
    summary: z.string().max(6000),
  })
  .strict();
