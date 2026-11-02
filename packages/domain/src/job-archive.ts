import { z } from "zod";

export const jobArchiveInput = z
  .object({
    operation: z.uuid(),
    customerId: z.string().min(1).max(200),
    contextVersion: z.number().int().positive(),
    version: z.number().int().positive(),
    archived: z.boolean(),
  })
  .strict();

export const jobListQuery = z
  .object({
    archived: z.enum(["true", "false"]).default("false"),
  })
  .strict();
