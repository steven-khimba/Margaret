import { describe, expect, it } from "vitest";
import { z } from "zod";
import { boundedVoiceContext } from "../apps/api/src/voice-context";
import { voiceSessionConfig } from "../apps/api/src/voice-session-config";
import { searchJobs } from "../apps/api/src/job-search";
import {
  jobSearchExcerpt,
  jobSearchInput,
} from "../packages/domain/src/job-search";
import { workspace } from "./helpers/workspace";

describe("Voice search review regressions", () => {
  it("bounds the entire duplicated startup context and discloses omitted whole records", () => {
    const sample = {
      id: "job-1",
      customer_id: "customer-1",
      context_version: 1,
      title: "Oak removal",
      customer: "Fixture",
      site: "Cork",
      trade: "tree_garden",
      status: "completed",
      scheduled_at: "2026-11-03T14:00:00Z",
      time_zone: "Europe/Dublin",
      duration_minutes: 60,
      archived_at: null,
      noteExcerpts: [],
    };
    const input = {
      scope: { customerId: "customer-1", jobId: "job-1", contextVersion: 1 },
      memories: Array.from({ length: 30 }, (_, index) => ({
        id: "memory-" + index,
        version: 1,
        kind: "preference",
        body: '樹"'.repeat(1000),
        scope: "business",
      })),
      jobs: [sample],
      notes: Array.from({ length: 10 }, (_, index) => ({
        id: "note-" + index,
        body: '樹"'.repeat(5000),
        version: 1,
      })),
      jobOverview: {
        jobs: Array.from({ length: 100 }, (_, index) => ({
          ...sample,
          id: "overview-" + index,
        })),
        total: 100,
        nextOffset: null,
        dateBasis: "scheduled_at",
        terms: [],
        scheduledFrom: "2026-10-27T14:00:00Z",
        scheduledBefore: "2026-11-17T14:00:00Z",
        includeArchived: false,
        offset: 0,
        asOf: "2026-11-03T14:00:00Z",
      },
    };
    const context = boundedVoiceContext(input);
    expect(new TextEncoder().encode(context).byteLength).toBeLessThanOrEqual(
      65536,
    );
    const parsed = z
      .object({
        scope: z.unknown(),
        notes: z.array(z.object({ body: z.string() })),
        jobOverview: z.object({
          total: z.number(),
          jobs: z.array(z.unknown()),
          nextOffset: z.number().nullable(),
        }),
        contextOmissions: z.object({
          notes: z.number(),
          overviewJobs: z.number(),
        }),
      })
      .parse(JSON.parse(context));
    expect(parsed.scope).toEqual(input.scope);
    expect(parsed.contextOmissions.notes).toBeGreaterThan(0);
    expect(
      parsed.notes.every((note) => note.body === input.notes[0]?.body),
    ).toBe(true);
    expect(parsed.notes.length + parsed.contextOmissions.notes).toBe(10);
    expect(parsed.jobOverview.total).toBe(100);
    expect(parsed.jobOverview.nextOffset).toBe(parsed.jobOverview.jobs.length);
    expect(input.notes).toHaveLength(10);
    expect(input.jobOverview.jobs).toHaveLength(100);
    const startup = {
      type: "session.started",
      session: voiceSessionConfig(
        context,
        undefined,
        true,
        true,
        true,
        true,
        undefined,
        true,
        true,
        true,
        true,
        true,
      ),
    };
    expect(
      new TextEncoder().encode(JSON.stringify(startup)).byteLength,
    ).toBeLessThan(524288);
  });

  it("matches Irish accents and apostrophes, rejects empty folded terms and permits returned deep offsets", async () => {
    const f = await workspace();
    try {
      const job = await f.createJob();
      await f.db.query(
        "UPDATE jobs SET customer='SÍNEAD O’BRIEN',title='Oak removal',site='Cork' WHERE id=$1",
        [job.id],
      );
      const input = jobSearchInput.parse({
        terms: ["sinead", "o'brien"],
        scheduledFrom: null,
        scheduledBefore: null,
        includeArchived: true,
        offset: 0,
      });
      const principal = {
        businessId: "local-business",
        userId: "local-owner",
        role: "owner",
      } as const;
      expect((await searchJobs(f.db, principal, input)).total).toBe(1);
      expect(
        jobSearchInput.safeParse({ ...input, terms: ["\u0301"] }).success,
      ).toBe(false);
      const deep = jobSearchInput.parse({ ...input, offset: 10020 });
      expect(await searchJobs(f.db, principal, deep)).toMatchObject({
        jobs: [],
        nextOffset: null,
        total: 1,
      });
    } finally {
      await f.close();
    }
  });

  it("keeps matching excerpts aligned after decomposed accents are folded", () => {
    const body = "a\u0301".repeat(900) + "Cut down the OAK at the gate.";
    const excerpt = jobSearchExcerpt(body, ["oak"]);
    expect(excerpt).toContain("Cut down the OAK");
    expect(excerpt.length).toBeLessThanOrEqual(600);
  });
});
