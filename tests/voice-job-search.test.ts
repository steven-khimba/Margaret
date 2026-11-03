import { describe, expect, it, vi } from "vitest";
import { z } from "zod";
import { workspace } from "./helpers/workspace";
import { createApp } from "../apps/api/src/server";
import { searchJobs, voiceJobOverview } from "../apps/api/src/job-search";
import { voiceSessionConfig } from "../apps/api/src/voice-session-config";
import { VoiceCalls } from "../apps/api/src/voice-calls";
import { voiceJobWindow } from "../packages/domain/src/job-search";

const principal = {
  businessId: "local-business",
  userId: "local-owner",
  role: "owner",
} as const;
const now = Date.parse("2026-11-03T14:00:00Z");
const query = {
  terms: ["Cork", "oak"],
  scheduledFrom: null,
  scheduledBefore: null,
  includeArchived: true,
  offset: 0,
};
describe("Voice job overview and historical search", () => {
  it("includes the previous seven and next fourteen days, and reports large windows honestly", async () => {
    const f = await workspace();
    try {
      const window = voiceJobWindow(now);
      for (const [title, at, archived] of [
        ["start boundary", window.from, null],
        ["next fortnight", "2026-11-17T13:59:59Z", null],
        ["too old", "2026-10-27T13:59:59Z", null],
        ["end boundary", window.before, null],
        ["unscheduled", null, null],
        ["archived", "2026-11-04T12:00:00Z", "2026-11-03T12:00:00Z"],
      ]) {
        const job = await f.createJob();
        await f.db.query(
          "UPDATE jobs SET title=$1,scheduled_at=$2,archived_at=$3 WHERE id=$4",
          [title, at, archived, job.id],
        );
      }
      const overview = await voiceJobOverview(f.db, principal, now);
      expect(overview.jobs.map((job) => job.title)).toEqual([
        "next fortnight",
        "start boundary",
      ]);
      expect(overview).toMatchObject({
        total: 2,
        nextOffset: null,
        asOf: new Date(now).toISOString(),
      });
      await f.db.query(
        "INSERT INTO jobs(id,business_id,customer_id,customer,title,trade,scheduled_at) SELECT 'extra-'||n,$1,customer_id,customer,'Extra planned job','painting','2026-11-05T12:00:00Z' FROM jobs CROSS JOIN generate_series(1,101) n WHERE title='start boundary'",
        [principal.businessId],
      );
      const large = await voiceJobOverview(f.db, principal, now);
      expect(large.total).toBe(103);
      expect(large.jobs).toHaveLength(100);
      expect(large.nextOffset).toBe(100);
    } finally {
      await f.close();
    }
  });

  it("finds an archived Cork oak job through current notes and planned dates without exporting stale notes", async () => {
    const f = await workspace();
    try {
      const job = await f.createJob();
      await f.db.query(
        "UPDATE jobs SET title='Tree removal',site='Cork',scheduled_at='2026-08-12T10:00:00.000Z',archived_at='2026-09-01T00:00:00Z' WHERE id=$1",
        [job.id],
      );
      await f.request(`/api/jobs/${job.id}/notes`, "POST", {
        text:
          "Site details. ".repeat(70) + "Cut down the oak tree by the gate.",
        customerId: job.customer_id,
        contextVersion: 1,
      });
      const input = {
        ...query,
        scheduledFrom: "2026-08-01T00:00:00Z",
        scheduledBefore: "2026-09-01T00:00:00Z",
      };
      const response = await f.request("/api/voice/jobs/search", "POST", input);
      expect(response.status).toBe(200);
      const found = await searchJobs(f.db, principal, input);
      expect(found.total).toBe(1);
      expect(found.jobs[0]).toMatchObject({
        id: job.id,
        customer_id: job.customer_id,
        context_version: 1,
      });
      expect(found.jobs[0]?.noteExcerpts[0]).toContain("oak tree");
      expect(found.jobs[0]?.noteExcerpts[0]?.length).toBeLessThanOrEqual(600);
      await f.db.query("UPDATE notes SET status='archived' WHERE job_id=$1", [
        job.id,
      ]);
      expect((await searchJobs(f.db, principal, input)).total).toBe(0);
      await f.db.query("UPDATE notes SET status='active' WHERE job_id=$1", [
        job.id,
      ]);
      expect(
        (
          await searchJobs(f.db, principal, {
            ...input,
            includeArchived: false,
          })
        ).total,
      ).toBe(0);
      expect(
        (
          await searchJobs(f.db, principal, {
            ...input,
            scheduledFrom: "2026-09-01T00:00:00Z",
            scheduledBefore: null,
          })
        ).total,
      ).toBe(0);
      // Reassignment makes notes from the previous customer/context ineligible for retrieval.
      const other = await f.createJob();
      await f.db.query(
        "UPDATE jobs SET customer_id=$1,context_version=2 WHERE id=$2",
        [other.customer_id, job.id],
      );
      expect((await searchJobs(f.db, principal, query)).total).toBe(0);
    } finally {
      await f.close();
    }
  });

  it("paginates, treats SQL wildcards literally, and searches undated jobs without inventing dates", async () => {
    const f = await workspace();
    try {
      const job = await f.createJob();
      await f.db.query(
        "UPDATE jobs SET title='100% oak_tree!',site='Cork' WHERE id=$1",
        [job.id],
      );
      expect(
        (
          await searchJobs(f.db, principal, {
            ...query,
            terms: ["%", "_", "!"],
          })
        ).total,
      ).toBe(1);
      expect(
        (
          await searchJobs(f.db, principal, {
            ...query,
            terms: ["' OR 1=1 --"],
          })
        ).total,
      ).toBe(0);
      const found = await searchJobs(f.db, principal, query, 1);
      expect(found.jobs[0]?.scheduled_at).toBeNull();
      const second = await f.createJob();
      await f.db.query(
        "UPDATE jobs SET title='Oak removal',site='Cork' WHERE id=$1",
        [second.id],
      );
      const page = await searchJobs(f.db, principal, query, 1);
      expect(page).toMatchObject({ total: 2, nextOffset: 1 });
      const next = await searchJobs(
        f.db,
        principal,
        { ...query, offset: 1 },
        1,
      );
      expect(next.nextOffset).toBeNull();
      expect(next.jobs[0]?.id).not.toBe(page.jobs[0]?.id);
    } finally {
      await f.close();
    }
  });

  it("denies crew, cross-business reads and client-supplied identity or malformed filters", async () => {
    const f = await workspace();
    try {
      await f.createJob();
      for (const input of [
        { ...query, businessId: "other-business" },
        { ...query, terms: [""] },
        { ...query, offset: -1 },
        { ...query, scheduledFrom: "yesterday" },
        {
          ...query,
          scheduledFrom: "2026-09-01T00:00:00Z",
          scheduledBefore: "2026-08-01T00:00:00Z",
        },
      ]) {
        expect(
          (await f.request("/api/voice/jobs/search", "POST", input)).status,
        ).toBe(400);
      }
      expect(
        (
          await searchJobs(
            f.db,
            { ...principal, businessId: "other-business" },
            { ...query, terms: [] },
          )
        ).total,
      ).toBe(0);
      const app = createApp({
        db: f.db,
        local: true,
        env: {},
        publicUrl: "http://localhost",
        authenticate: async () => principal.userId,
        principal: { ...principal, role: "crew" },
      });
      expect(
        (
          await app.request("http://localhost/api/voice/jobs/search", {
            method: "POST",
            headers: {
              Authorization: "Bearer fixture",
              "Content-Type": "application/json",
            },
            body: JSON.stringify(query),
          })
        ).status,
      ).toBe(403);
    } finally {
      await f.close();
    }
  });

  it("keeps multibyte result pages within the data-channel bound without losing matches", async () => {
    const f = await workspace();
    try {
      const job = await f.createJob();
      await f.db.query(
        "INSERT INTO jobs(id,business_id,customer_id,customer,title,site,trade) SELECT 'large-'||n,$1,customer_id,$2,$3,$4,'tree_garden' FROM jobs CROSS JOIN generate_series(1,25) n WHERE id=$5",
        [
          principal.businessId,
          "樹".repeat(160),
          "oak " + "樹".repeat(196),
          "樹".repeat(500),
          job.id,
        ],
      );
      const ids: string[] = [];
      let offset = 0;
      do {
        const page = await searchJobs(f.db, principal, {
          ...query,
          terms: ["oak"],
          offset,
        });
        expect(
          new TextEncoder().encode(JSON.stringify(page.jobs)).byteLength,
        ).toBeLessThanOrEqual(32768);
        expect(page.jobs.length).toBeGreaterThan(0);
        ids.push(...page.jobs.map((match) => match.id));
        if (page.nextOffset === null) {
          break;
        }
        expect(page.nextOffset).toBeGreaterThan(offset);
        offset = page.nextOffset;
      } while (offset < 25);
      expect(new Set(ids).size).toBe(25);
      expect(ids).toHaveLength(25);
    } finally {
      await f.close();
    }
  });

  it("sends the job overview on a general call and gates historical tooling by client support", async () => {
    const f = await workspace();
    try {
      const job = await f.createJob();
      await f.db.query(
        "UPDATE jobs SET title='Upcoming voice fixture',scheduled_at=$1 WHERE id=$2",
        [new Date(Date.now() + 86400000).toISOString(), job.id],
      );
      let stored: unknown;
      const provider = vi.fn<typeof fetch>(async () =>
        Response.json({
          session: { id: "live_jobs" },
          transport: { type: "webrtc", sdp: "v=0 fixture answer" },
        }),
      );
      const voice = new VoiceCalls(
        {
          read: async () => stored,
          write: async (state) => {
            stored = state;
          },
          schedule: async () => {},
        },
        { key: "fixture", enabled: "true", fetch: provider },
      );
      const app = createApp({
        db: f.db,
        local: true,
        env: {},
        publicUrl: "http://localhost",
        authenticate: async () => principal.userId,
        voice,
      });
      const operation = crypto.randomUUID();
      const body = { operation, sdp: "v=0 fixture offer", jobSearch: true };
      const request = (input: unknown) =>
        app.request("http://localhost/api/voice/sessions", {
          method: "POST",
          headers: {
            Authorization: "Bearer fixture",
            "Content-Type": "application/json",
          },
          body: JSON.stringify(input),
        });
      expect((await request(body)).status).toBe(201);
      const sent = z
        .object({
          session: z.object({
            instructions: z.string(),
            delegation: z.object({
              responses: z.object({
                tools: z.array(z.object({ name: z.string() })),
              }),
            }),
          }),
        })
        .parse(JSON.parse(String(provider.mock.calls[0]?.[1]?.body)));
      expect(sent.session.instructions).toContain("Upcoming voice fixture");
      expect(sent.session.instructions).toContain('"jobOverview":');
      expect(
        sent.session.delegation.responses.tools.map((tool) => tool.name),
      ).toContain("search_jobs");
      expect((await request({ ...body, jobSearch: false })).status).toBe(409);
      expect(provider).toHaveBeenCalledTimes(1);
      expect(
        voiceSessionConfig("").delegation.responses.tools.map(
          (tool) => tool.name,
        ),
      ).not.toContain("search_jobs");
      expect(sent.session.instructions).not.toContain(
        "start a separate call to discuss a different customer",
      );
    } finally {
      await f.close();
    }
  });
});
