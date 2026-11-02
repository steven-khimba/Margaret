import { describe, expect, it } from "vitest";
import { z } from "zod";
import { workspace } from "./helpers/workspace";
import { noteRecord } from "../packages/domain/src/notes";
import { voiceSessionConfig } from "../apps/api/src/voice-session-config";
import {
  resolveScope,
  selectedContext,
} from "../apps/api/src/learning-context";
import { VoiceCalls } from "../apps/api/src/voice-calls";
import { createApp } from "../apps/api/src/server";

const principal = {
  businessId: "local-business",
  userId: "local-owner",
  role: "owner",
} as const;

describe("Reviewed call notes", () => {
  it("gates the tool for compatible clients and requires caller review", () => {
    expect(
      voiceSessionConfig("").delegation.responses.tools.map((t) => t.name),
    ).not.toContain("prepare_note");
    const config = voiceSessionConfig(
      "",
      undefined,
      false,
      false,
      false,
      false,
      undefined,
      false,
      false,
      false,
      true,
    );
    expect(config.delegation.responses.tools.map((t) => t.name)).toContain(
      "prepare_note",
    );
    expect(config.instructions).toContain("Preparing is not saving");
    expect(config.delegation.responses.instructions).toContain("exact noteId");
  });

  it("carries the native capability to provider configuration and binds retries to it", async () => {
    const f = await workspace();
    let stored: unknown;
    let providerConfig: unknown;
    const calls = new VoiceCalls(
      {
        read: async () => stored,
        write: async (value) => {
          stored = value;
        },
        schedule: async () => {},
      },
      {
        key: "fixture",
        enabled: "true",
        fetch: async (_url, options) => {
          providerConfig = JSON.parse(String(options?.body)) as unknown;
          return Response.json({
            session: { id: "live_fixture" },
            transport: { type: "webrtc", sdp: "v=0 fixture answer" },
          });
        },
      },
    );
    try {
      const app = createApp({
        db: f.db,
        local: true,
        env: {},
        publicUrl: "http://localhost",
        voice: calls,
        authenticate: async () => principal.userId,
      });
      const operation = crypto.randomUUID();
      const start = (enabled: boolean) =>
        app.request("http://localhost/api/voice/sessions", {
          method: "POST",
          headers: {
            Authorization: "Bearer fixture",
            "Content-Type": "application/json",
          },
          body: JSON.stringify({
            operation,
            sdp: "v=0 fixture offer",
            noteManagement: enabled,
          }),
        });
      expect((await start(true)).status).toBe(201);
      const configured = z
        .object({
          session: z.object({
            delegation: z.object({
              responses: z.object({
                tools: z.array(z.object({ name: z.string() })),
              }),
            }),
          }),
        })
        .parse(providerConfig);
      expect(
        configured.session.delegation.responses.tools.map((t) => t.name),
      ).toContain("prepare_note");
      expect((await start(true)).status).toBe(201);
      expect((await start(false)).status).toBe(409);
    } finally {
      await f.close();
    }
  });

  it("adds, replaces and archives once per confirmed operation while retaining the archived body", async () => {
    const f = await workspace();
    try {
      const job = await f.createJob();
      const context = {
        jobId: job.id,
        customerId: job.customer_id,
        contextVersion: 1,
      };
      const add = {
        operation: crypto.randomUUID(),
        confirmed: true,
        change: { ...context, action: "add", text: "Gate is 90 cm wide." },
      };
      expect(
        (
          await f.request("/api/voice/notes", "POST", {
            ...add,
            confirmed: false,
          })
        ).status,
      ).toBe(400);
      const first = noteRecord.parse(
        await (await f.request("/api/voice/notes", "POST", add)).json(),
      );
      expect(first).toMatchObject({ version: 1, status: "active" });
      expect(
        noteRecord.parse(
          await (await f.request("/api/voice/notes", "POST", add)).json(),
        ).id,
      ).toBe(first.id);
      const update = {
        operation: crypto.randomUUID(),
        confirmed: true,
        change: {
          ...context,
          action: "update",
          noteId: first.id,
          version: 1,
          text: "Gate is 95 cm wide. Bring the narrow wheelbarrow.",
        },
      };
      const saved = noteRecord.parse(
        await (await f.request("/api/voice/notes", "POST", update)).json(),
      );
      expect(saved).toMatchObject({
        id: first.id,
        version: 2,
        body: update.change.text,
      });
      // A retry after a lost reply returns the receipt despite the advanced note version.
      expect(
        noteRecord.parse(
          await (await f.request("/api/voice/notes", "POST", update)).json(),
        ).version,
      ).toBe(2);
      expect(
        (
          await f.request("/api/voice/notes", "POST", {
            ...update,
            operation: crypto.randomUUID(),
          })
        ).status,
      ).toBe(409);
      expect(
        (
          await f.request("/api/voice/notes", "POST", {
            ...update,
            change: { ...update.change, text: "Different content" },
          })
        ).status,
      ).toBe(409);
      const archive = {
        operation: crypto.randomUUID(),
        confirmed: true,
        change: { ...context, action: "archive", noteId: first.id, version: 2 },
      };
      expect(
        noteRecord.parse(
          await (await f.request("/api/voice/notes", "POST", archive)).json(),
        ),
      ).toMatchObject({ body: saved.body, version: 3, status: "archived" });
      expect(
        (await f.request("/api/voice/notes", "POST", archive)).status,
      ).toBe(200);
      expect(
        z
          .object({ notes: z.array(z.unknown()) })
          .parse(await (await f.request(`/api/jobs/${job.id}`)).json()).notes,
      ).toEqual([]);
      const scope = await resolveScope(f.db, principal, context);
      expect((await selectedContext(f.db, principal, scope, "")).notes).toEqual(
        [],
      );
      expect((await f.db.query("SELECT id FROM notes")).rows).toHaveLength(1);
      expect(
        (
          await f.db.query(
            "SELECT kind FROM audit WHERE kind LIKE 'note.%' ORDER BY created_at",
          )
        ).rows.map((r) => r.kind),
      ).toEqual(["note.created", "note.updated", "note.archived"]);
    } finally {
      await f.close();
    }
  });

  it("rejects mismatched jobs, customers, context, callers and crew", async () => {
    const f = await workspace();
    try {
      const job = await f.createJob();
      const other = await f.createJob();
      const context = {
        jobId: job.id,
        customerId: job.customer_id,
        contextVersion: 1,
      };
      const post = (change: unknown) =>
        f.request("/api/voice/notes", "POST", {
          operation: crypto.randomUUID(),
          confirmed: true,
          change,
        });
      const added = noteRecord.parse(
        await (
          await post({ ...context, action: "add", text: "Original" })
        ).json(),
      );
      const edit = {
        ...context,
        action: "update",
        noteId: added.id,
        version: 1,
        text: "Changed",
      };
      expect(
        (
          await post({
            ...edit,
            jobId: other.id,
            customerId: other.customer_id,
          })
        ).status,
      ).toBe(409);
      expect(
        (await post({ ...edit, customerId: other.customer_id })).status,
      ).toBe(409);
      expect((await post({ ...edit, contextVersion: 2 })).status).toBe(409);
      for (const role of ["crew", "admin"] as const) {
        const p = {
          ...principal,
          businessId:
            role === "admin" ? "other-business" : principal.businessId,
          role,
          userId: role === "admin" ? "other-business-owner" : principal.userId,
        };
        const app = createApp({
          db: f.db,
          local: true,
          env: {},
          publicUrl: "http://localhost",
          authenticate: async () => p.userId,
          principal: p,
        });
        // Crew lacks office access. A different workspace cannot find this job.
        const response = await app.request("http://localhost/api/voice/notes", {
          method: "POST",
          headers: {
            Authorization: "Bearer fixture",
            "Content-Type": "application/json",
          },
          body: JSON.stringify({
            operation: crypto.randomUUID(),
            confirmed: true,
            change: role === "crew" ? edit : { ...edit, jobId: "missing-job" },
          }),
        });
        expect(response.status).toBe(role === "crew" ? 403 : 404);
      }
      await f.request(`/api/jobs/${job.id}/customer`, "POST", {
        customerId: other.customer_id,
        version: 1,
      });
      expect((await post(edit)).status).toBe(409);
      expect(
        (
          await f.db.query("SELECT body,version FROM notes WHERE id=$1", [
            added.id,
          ])
        ).rows[0],
      ).toEqual({ body: "Original", version: 1 });
    } finally {
      await f.close();
    }
  });

  it("withdraws obsolete learning sources on changes and respects note exclusion", async () => {
    const f = await workspace();
    try {
      await f.request("/api/learning/settings", "PATCH", {
        enabled: true,
        generation: 1,
      });
      const job = await f.createJob();
      const context = {
        jobId: job.id,
        customerId: job.customer_id,
        contextVersion: 1,
      };
      const post = (change: unknown) =>
        f.request("/api/voice/notes", "POST", {
          operation: crypto.randomUUID(),
          confirmed: true,
          change,
        });
      const added = noteRecord.parse(
        await (
          await post({ ...context, action: "add", text: "Original note" })
        ).json(),
      );
      expect(
        (await f.db.query("SELECT body FROM learning_sources")).rows,
      ).toEqual([{ body: "Original note" }]);
      await f.db.query(
        "INSERT INTO memories(id,business_id,kind,body,source,confirmed_by,status,scope_id) SELECT 'derived',business_id,'preference','Old learned wording','note','','learned',scope_id FROM learning_sources WHERE business_id=$1",
        [principal.businessId],
      );
      await f.db.query(
        "INSERT INTO learning_evidence(business_id,memory_id,source_id,group_key,explicit) SELECT $1,'derived',id,group_key,0 FROM learning_sources WHERE business_id=$1",
        [principal.businessId],
      );
      await post({
        ...context,
        action: "update",
        noteId: added.id,
        version: 1,
        text: "Corrected note",
      });
      expect(
        (await f.db.query("SELECT body FROM learning_sources")).rows,
      ).toEqual([{ body: "Corrected note" }]);
      expect(
        (
          await f.db.query(
            "SELECT status,version FROM memories WHERE id='derived'",
          )
        ).rows[0],
      ).toEqual({ status: "review", version: 2 });
      const scope = await resolveScope(f.db, principal, context);
      expect(
        (await selectedContext(f.db, principal, scope, "")).memories,
      ).toEqual([]);
      await post({
        ...context,
        action: "archive",
        noteId: added.id,
        version: 2,
      });
      expect(
        (await f.db.query("SELECT id FROM learning_sources")).rows,
      ).toEqual([]);
      expect((await f.db.query("SELECT id FROM learning_jobs")).rows).toEqual(
        [],
      );
      await post({
        ...context,
        action: "add",
        text: "Private note",
        excludeLearning: true,
      });
      expect(
        (await f.db.query("SELECT id FROM learning_sources")).rows,
      ).toEqual([]);
    } finally {
      await f.close();
    }
  });
});
