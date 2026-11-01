import { z } from "zod";

export const learningContext = z
  .object({
    customerId: z.string().min(1).max(200).optional(),
    jobId: z.string().min(1).max(200).optional(),
    contextVersion: z.number().int().positive().optional(),
  })
  .strict();
export type LearningContext = z.infer<typeof learningContext>;
// HTTP writes must carry the identity the user selected, not resolve a new one
// silently after a different device changes the job's customer.
export const boundLearningContext = z.union([
  learningContext.omit({ jobId: true, contextVersion: true }),
  learningContext.required({
    jobId: true,
    customerId: true,
    contextVersion: true,
  }),
]);
export const preferenceValues = {
  tone: ["plain", "warm", "formal"],
  detail: ["brief", "detailed"],
  presentation: ["paragraphs", "bullet_points"],
  contact_time: ["morning", "afternoon", "evening", "weekdays"],
  planning: [
    "keep_friday_afternoons_clear",
    "group_visits_by_area",
    "leave_travel_time",
  ],
} as const;
export const candidateSchema = z
  .object({
    category: z.enum([
      "tone",
      "detail",
      "presentation",
      "contact_time",
      "planning",
      "other",
    ]),
    value: z.string().trim().min(1).max(500),
    explicit: z.boolean(),
    correction: z.boolean(),
    // An exact source excerpt is required, not a model's invented justification.
    evidence: z.string().min(1).max(1000),
  })
  .strict();
export type Candidate = z.infer<typeof candidateSchema>;
export function automaticPreference(candidate: Candidate): boolean {
  return (
    candidate.category !== "other" &&
    preferenceValues[candidate.category].some(
      (value) => value === candidate.value,
    )
  );
}
export function preferenceBody(
  candidate: Pick<Candidate, "category" | "value">,
): string {
  if (candidate.category === "other") {
    return candidate.value;
  }
  return `${candidate.category.replaceAll("_", " ")}: ${candidate.value.replaceAll("_", " ")}`;
}
export function memoryActive(status: string): boolean {
  return status === "confirmed" || status === "learned";
}
export const assistantInput = z
  .object({
    message: z.string().trim().min(1).max(4000),
    context: boundLearningContext.default({}),
    conversationId: z.string().min(1).max(200).optional(),
    excludeLearning: z.boolean().default(false),
  })
  .strict();
export const memoryInput = z.object({
  body: z.string().trim().min(1).max(2000),
  kind: z.enum(["fact", "preference", "procedure"]),
  confirmed: z.literal(true),
  context: boundLearningContext.default({}),
});
export const reviewInput = z
  .object({
    version: z.number().int().positive(),
    action: z.enum(["confirm", "reject", "edit"]),
    body: z.string().trim().min(1).max(2000).optional(),
  })
  .strict();
export const draftInput = z
  .object({
    context: boundLearningContext,
    kind: z.enum(["customer_reply", "planning_note", "quote_description"]),
    instruction: z.string().trim().min(1).max(4000),
  })
  .strict();
export function relevance(body: string, query: string): number {
  const tokens = new Set(query.toLowerCase().match(/[\p{L}\p{N}]{3,}/gu) ?? []);
  const text = body.toLowerCase();
  return [...tokens].reduce(
    (score, token) => score + Number(text.includes(token)),
    0,
  );
}
