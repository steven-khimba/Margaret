import { z } from "zod";

export const JobAddressInput = z
  .object({
    customerId: z.string().min(1).max(200),
    contextVersion: z.number().int().positive(),
    version: z.number().int().positive(),
    site: z.string().trim().max(500),
  })
  .strict();
