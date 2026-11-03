import { z } from "zod";
export const timeZone = z
  .string()
  .min(1)
  .max(80)
  .refine((value) => {
    try {
      new Intl.DateTimeFormat("en", { timeZone: value });
      return true;
    } catch {
      return false;
    }
  }, "Use a valid time zone");
export const plannedTime = z.iso.datetime({ offset: true });
export const jobDuration = z.number().int().min(1).max(1440);
export const ScheduleInput = z
  .object({
    customerId: z.string().min(1).max(200),
    contextVersion: z.number().int().positive(),
    version: z.number().int().positive(),
    scheduledAt: plannedTime.nullable(),
    timeZone,
    durationMinutes: jobDuration.nullable().optional(),
  })
  .strict();

export const voiceScheduleSubmission = z
  .object({
    operation: z.uuid(),
    confirmed: z.literal(true),
    jobId: z.string().min(1).max(200),
    change: ScheduleInput,
  })
  .strict();
