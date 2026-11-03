import { describe, expect, it } from "vitest";
import { workspace } from "./helpers/workspace";
import { jobRecord } from "../packages/domain/src/contracts";
import { voiceSessionConfig } from "../apps/api/src/voice-session-config";

describe("Voice job continuity and planned time", () => {
  it("offers new tools only to capable clients and keeps older retry identities stable", () => {
    const old = voiceSessionConfig("");
    const current = voiceSessionConfig(
      "",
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
      true,
    );
    expect(old.delegation.responses.tools.map((t) => t.name)).not.toContain(
      "prepare_schedule",
    );
    expect(old.delegation.responses.tools.map((t) => t.name)).not.toContain(
      "end_code_capture",
    );
    expect(current.delegation.responses.tools.map((t) => t.name)).toEqual(
      expect.arrayContaining([
        "prepare_schedule",
        "end_code_capture",
        "prepare_job",
      ]),
    );
    for (const instructions of [
      current.instructions,
      current.delegation.responses.instructions,
    ]) {
      expect(instructions).toContain("prepare_job FIRST");
      expect(instructions).toContain(
        "never ask the caller to repeat a clear address",
      );
    }
    expect(current.instructions).toContain("same turn as the goodbye");
    expect(current.delegation.responses.instructions).toContain(
      "call end_call immediately",
    );
  });
  it("saves the reviewed phone with the new customer and safely replays an exact planned-time confirmation", async () => {
    const f = await workspace();
    try {
      const creation = {
        operation: crypto.randomUUID(),
        confirmed: true,
        job: {
          customer: "Sample customer",
          title: "Remove a stump",
          site: "Sample cottage, Galway",
          trade: "tree_garden",
          phone: "087 123 4567",
          durationMinutes: 240,
        },
      };
      const response = await f.request("/api/voice/jobs", "POST", creation);
      expect(response.status).toBe(201);
      const job = jobRecord.parse(await response.json());
      const customers = await f.db.query(
        "SELECT phone FROM customers WHERE business_id=$1 AND id=$2",
        ["local-business", job.customer_id],
      );
      expect(customers.rows[0]?.phone).toBe("+353871234567");
      expect(
        (await f.request("/api/voice/jobs", "POST", creation)).status,
      ).toBe(201);
      const input = {
        operation: crypto.randomUUID(),
        confirmed: true,
        jobId: job.id,
        change: {
          customerId: job.customer_id,
          contextVersion: job.context_version,
          version: job.version,
          scheduledAt: "2026-11-05T08:00:00Z",
          timeZone: "Europe/Dublin",
          durationMinutes: 240,
        },
      };
      expect(
        (
          await f.request("/api/voice/schedule", "POST", {
            ...input,
            confirmed: false,
          })
        ).status,
      ).toBe(400);
      expect(
        (
          await f.request("/api/voice/schedule", "POST", {
            ...input,
            change: { ...input.change, customerId: "someone-else" },
          })
        ).status,
      ).toBe(409);
      const first = await f.request("/api/voice/schedule", "POST", input);
      expect(first.status).toBe(200);
      const saved = jobRecord.passthrough().parse(await first.json());
      expect(saved.version).toBe(job.version + 1);
      expect(saved.scheduled_at).toBe("2026-11-05T08:00:00.000Z");
      const replay = await f.request("/api/voice/schedule", "POST", input);
      expect(replay.status).toBe(200);
      expect(await replay.json()).toEqual(saved);
      expect(
        (
          await f.request("/api/voice/schedule", "POST", {
            ...input,
            change: { ...input.change, scheduledAt: null },
          })
        ).status,
      ).toBe(409);
      expect(
        (
          await f.request("/api/voice/schedule", "POST", {
            ...input,
            operation: crypto.randomUUID(),
          })
        ).status,
      ).toBe(409);
      expect(
        (
          await f.db.query(
            "SELECT id FROM audit WHERE kind='job.schedule.updated'",
          )
        ).rows,
      ).toHaveLength(1);
      await f.db.query(
        "UPDATE jobs SET context_version=context_version+1 WHERE id=$1",
        [job.id],
      );
      expect(
        (await f.request("/api/voice/schedule", "POST", input)).status,
      ).toBe(409);
      expect(
        (
          await f.request("/api/voice/jobs", "POST", {
            ...creation,
            operation: crypto.randomUUID(),
            job: { ...creation.job, phone: "not a number" },
          })
        ).status,
      ).toBe(400);
      expect((await f.db.query("SELECT id FROM jobs")).rows).toHaveLength(1);
    } finally {
      await f.close();
    }
  });
});
