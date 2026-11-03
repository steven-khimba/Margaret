import { z } from "zod";
import { plannedTime } from "./schedule";

// SQLite's built-in lower() folds ASCII only. Keep Irish vowel accents and
// apostrophe variants consistent with the local PostgreSQL search path.
export const jobSearchFolds = [
  ["Á", "a"],
  ["á", "a"],
  ["É", "e"],
  ["é", "e"],
  ["Í", "i"],
  ["í", "i"],
  ["Ó", "o"],
  ["ó", "o"],
  ["Ú", "u"],
  ["ú", "u"],
  ["\u0301", ""],
  ["’", "'"],
  ["‘", "'"],
] as const;

export function foldJobSearch(value: string) {
  let folded = value.toLowerCase();
  for (const [from, to] of jobSearchFolds) {
    folded = folded.replaceAll(from, to);
  }
  return folded;
}
const foldedCharacters = new Map<string, string>(jobSearchFolds);

export function jobSearchExcerpt(body: string, terms: string[]) {
  const folded = foldJobSearch(body);
  const positions = terms
    .map((term) => folded.indexOf(foldJobSearch(term)))
    .filter((index) => index >= 0);
  const position = positions.length ? Math.min(...positions) : 0;
  let original = 0;
  let normalized = 0;
  for (const character of body) {
    if (normalized >= position) {
      break;
    }
    original += character.length;
    normalized += (foldedCharacters.get(character) ?? character.toLowerCase())
      .length;
  }
  const start = Math.max(0, original - 150);
  return body.slice(start, start + 600);
}

export const jobSearchInput = z
  .object({
    terms: z
      .array(
        z
          .string()
          .trim()
          .min(1)
          .max(80)
          .refine((term) => foldJobSearch(term).trim().length > 0),
      )
      .max(8),
    scheduledFrom: plannedTime.nullable(),
    scheduledBefore: plannedTime.nullable(),
    includeArchived: z.boolean(),
    offset: z.number().int().min(0).max(Number.MAX_SAFE_INTEGER),
  })
  .strict()
  .refine(
    (value) =>
      !value.scheduledFrom ||
      !value.scheduledBefore ||
      Date.parse(value.scheduledFrom) < Date.parse(value.scheduledBefore),
    "The planned date range must end after it starts",
  );
export type JobSearchInput = z.infer<typeof jobSearchInput>;

export const jobSearchRecord = z.object({
  id: z.string().max(200),
  customer_id: z.string().max(200),
  context_version: z.number().int().positive(),
  title: z.string().max(200),
  customer: z.string().max(160),
  site: z.string().max(500),
  trade: z.string().max(80),
  status: z.string().max(80),
  scheduled_at: z.string().max(80).nullable(),
  time_zone: z.string().max(80),
  duration_minutes: z.number().nullable(),
  archived_at: z.string().max(80).nullable(),
});

/** Rolling time window: previous seven days, through the next fourteen days. */
export function voiceJobWindow(now: number) {
  const day = 86400000;
  return {
    from: new Date(now - 7 * day).toISOString(),
    before: new Date(now + 14 * day).toISOString(),
  };
}
