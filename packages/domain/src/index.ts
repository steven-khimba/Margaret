import { plannedTime, timeZone, jobDuration } from "./schedule";
import { z } from "zod";
import { noteFilesInput } from "./note-attachments";
export type Role = "owner" | "admin" | "crew";
export type Principal = { userId: string; businessId: string; role: Role };
export const JobInput = z.object({
  customerId: z.string().min(1).max(200).optional(),
  customer: z.string().trim().min(1).max(160),
  email: z.email().optional().or(z.literal("")),
  phone: z.string().trim().max(50).nullable().optional(),
  title: z.string().trim().min(1).max(200),
  site: z.string().max(500).default(""),
  scheduledAt: plannedTime.nullable().optional(),
  timeZone: timeZone.optional(),
  durationMinutes: jobDuration.nullable().optional(),
  trade: z
    .enum(["painting", "plumbing", "tree_garden", "unspecified"])
    .default("painting"),
});
export const NoteInput = z
  .object({
    customerId: z.string().min(1).optional(),
    contextVersion: z.number().int().positive().optional(),
    text: z.string().trim().max(10000),
    excludeLearning: z.boolean().default(false),
    attachments: noteFilesInput.optional(),
  })
  .refine(
    (note) => note.text.length > 0 || (note.attachments?.length ?? 0) > 0,
    "Write a note or add a photo or file.",
  );
export const QuoteInput = z.object({
  version: z.number().int().positive(),
  excludeLearning: z.boolean().default(false),
  lines: z
    .array(
      z.object({
        description: z.string().trim().min(1).max(500),
        quantity: z.number().int().positive().max(10000),
        unitMinor: z.number().int().nonnegative().max(100000000),
        taxBps: z.number().int().min(0).max(10000).default(0),
      }),
    )
    .min(1)
    .max(100),
  terms: z
    .string()
    .max(5000)
    .default("Valid for 30 days. Additional work requires agreement."),
});
export type QuoteLines = z.infer<typeof QuoteInput>["lines"];
// Persisted quote inputs predate customer binding; only new submissions require it.
export const QuoteSubmission = QuoteInput.extend({
  customerId: z.string().min(1),
  contextVersion: z.number().int().positive(),
});
export function totals(lines: QuoteLines) {
  let net = 0n,
    tax = 0n;
  for (const l of lines) {
    if (
      ![l.quantity, l.unitMinor, l.taxBps].every(
        (value) => Number.isSafeInteger(value) && value >= 0,
      )
    ) {
      throw new Error("Amounts must be nonnegative safe integers");
    }
    const n = BigInt(l.quantity) * BigInt(l.unitMinor);
    net += n;
    tax += (n * BigInt(l.taxBps) + 5000n) / 10000n;
  }
  if (net + tax > BigInt(Number.MAX_SAFE_INTEGER)) {
    throw new Error("Amount exceeds supported precision");
  }
  return { net: Number(net), tax: Number(tax), total: Number(net + tax) };
}
export const JobStatus = z.enum([
  "enquiry",
  "visit_planned",
  "quoted",
  "accepted",
  "in_progress",
  "completed",
  "cancelled",
]);
const transitions: Record<string, string[]> = {
  enquiry: ["visit_planned", "quoted", "cancelled"],
  visit_planned: ["quoted", "cancelled"],
  quoted: ["accepted", "cancelled"],
  accepted: ["in_progress", "cancelled"],
  in_progress: ["completed", "cancelled"],
  completed: [],
  cancelled: [],
};
export function canTransition(from: string, to: string) {
  return transitions[from]?.includes(to) ?? false;
}
export function canApprove(role: Role) {
  return role === "owner";
}
export function formatMoney(minor: number, currency = "EUR") {
  return new Intl.NumberFormat("en-IE", { style: "currency", currency }).format(
    minor / 100,
  );
}
