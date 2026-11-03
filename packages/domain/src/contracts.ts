import { z } from "zod";
import { noteFile } from "./note-attachments";
import { QuoteInput } from "./index";
export const jobRecord = z.object({
  id: z.string(),
  title: z.string(),
  customer: z.string(),
  customer_id: z.string().nullable().optional(),
  context_version: z.number().int().positive().optional(),
  site: z.string(),
  scheduled_at: z.string().nullable().optional(),
  time_zone: z.string().optional(),
  duration_minutes: z.number().int().min(1).max(1440).nullable().optional(),
  status: z.string(),
  archived_at: z.iso.datetime().nullable().optional(),
  version: z.number().int(),
  email: z.string().optional(),
  published_quote_id: z.string().nullable().optional(),
});
export const quoteRecord = z.object({
  id: z.string(),
  version: z.number().int(),
  lines: QuoteInput.shape.lines,
  terms: z.string(),
  net: z.number(),
  tax: z.number(),
  total: z.number(),
  currency: z.string(),
  status: z.string(),
});
export const actionRecord = z.object({
  id: z.string(),
  kind: z.string(),
  status: z.string(),
  payload_hash: z.string(),
  payload: z.object({
    quoteId: z.string(),
    input: QuoteInput,
    version: z.number(),
    title: z.string(),
    customer: z.string(),
    currency: z.string(),
    net: z.number(),
    tax: z.number(),
    total: z.number(),
  }),
  result: z
    .object({ url: z.string(), delivery: z.string().optional() })
    .nullable()
    .optional(),
  expires_at: z.string(),
});
export const messageRecord = z.object({
  id: z.string(),
  threadId: z.string().optional(),
  from: z.string(),
  subject: z.string(),
  date: z.string(),
  snippet: z.string(),
});
export const workspaceRecord = z.object({
  business: z.object({
    name: z.string(),
    country: z.string(),
    currency: z.string(),
    plan: z.string(),
  }),
  principal: z.object({ role: z.string() }),
  mode: z.string(),
  jobs: z.array(jobRecord),
  actions: z.array(actionRecord),
  memories: z.array(
    z.object({ id: z.string(), kind: z.string(), body: z.string() }),
  ),
  connections: z.array(
    z.object({ provider: z.string(), external_id: z.string() }),
  ),
  usage: z.array(z.object({ kind: z.string(), units: z.number() })),
});
export const jobDetail = jobRecord.extend({
  notes: z.array(
    z.object({
      id: z.string(),
      body: z.string(),
      created_at: z.string(),
      attachments: z.array(noteFile).max(5).optional(),
    }),
  ),
  quotes: z.array(quoteRecord),
});
