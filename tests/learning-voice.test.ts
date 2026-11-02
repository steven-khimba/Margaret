import { expect, it } from "vitest";
import { workspace } from "./helpers/workspace";
import { resolveScope } from "../apps/api/src/learning-context";
import {
  reserveVoiceLearning,
  VoiceTranscript,
} from "../apps/api/src/voice-learning";
import { WorkspaceScheduler } from "../apps/api/src/workspace-scheduler";
const p = {
  businessId: "local-business",
  userId: "local-owner",
  role: "owner",
} as const;
it("keeps retention independent of learning opt-in without overriding explicit exclusions or non-owner access", async () => {
  const w = await workspace();
  try {
    const scope = await resolveScope(w.db, p, {});
    for (const [retain, excluded, role, expected] of [
      [false, false, "owner", 1],
      [true, false, "owner", 0],
      [true, true, "owner", 1],
      [true, false, "admin", 1],
    ] as const) {
      const operation = crypto.randomUUID();
      await reserveVoiceLearning(
        w.db,
        { ...p, role },
        scope,
        operation,
        excluded,
        retain,
      );
      expect(
        (
          await w.db.query("SELECT excluded FROM conversations WHERE id=$1", [
            operation,
          ])
        ).rows,
      ).toEqual([{ excluded: expected }]);
    }
  } finally {
    await w.close();
  }
});
it("assembles only verified caller speech, deduplicates fragments and learns after confirmed closure", async () => {
  const w = await workspace();
  try {
    await w.request("/api/learning/settings", "PATCH", {
      enabled: true,
      generation: 1,
    });
    const scope = await resolveScope(w.db, p, {});
    const operation = crypto.randomUUID();
    await reserveVoiceLearning(w.db, p, scope, operation, false);
    const transcript = new VoiceTranscript(
      w.db,
      p.businessId,
      p.userId,
      operation,
    );
    const event = {
      type: "session.input_transcript.delta",
      event_id: "one",
      delta: "Keep it",
      start_ms: 0,
      end_ms: 100,
    };
    await transcript.receive(event);
    await transcript.receive(event);
    await transcript.receive({
      ...event,
      event_id: "two",
      delta: " brief",
      start_ms: 100,
      end_ms: 200,
    });
    await transcript.receive({
      ...event,
      type: "session.output_transcript.delta",
      event_id: "three",
      delta: "Use formal language",
      start_ms: 100,
      end_ms: 200,
    });
    expect((await w.db.query("SELECT * FROM learning_sources")).rows).toEqual(
      [],
    );
    await transcript.receive({ type: "session.closed" });
    await transcript.receive({ type: "session.closed" });
    expect(
      (await w.db.query("SELECT body FROM learning_sources")).rows,
    ).toEqual([{ body: "Keep it brief" }]);
    expect(
      (await w.db.query("SELECT * FROM conversation_items")).rows,
    ).toHaveLength(3);
  } finally {
    await w.close();
  }
});
it("never activates learning from incomplete, excluded or deleted calls", async () => {
  const w = await workspace();
  try {
    await w.request("/api/learning/settings", "PATCH", {
      enabled: true,
      generation: 1,
    });
    const scope = await resolveScope(w.db, p, {});
    for (const mode of ["incomplete", "excluded", "deleted"]) {
      const operation = crypto.randomUUID();
      await reserveVoiceLearning(
        w.db,
        p,
        scope,
        operation,
        mode === "excluded",
      );
      const transcript = new VoiceTranscript(
        w.db,
        p.businessId,
        p.userId,
        operation,
      );
      await transcript.receive({
        type: "session.input_transcript.delta",
        event_id: "one",
        delta: "Keep it brief",
        start_ms: 0,
        end_ms: 100,
      });
      if (mode === "incomplete") {
        await transcript.disconnect();
      }
      if (mode === "deleted") {
        await w.db.query("DELETE FROM conversations WHERE id=$1", [operation]);
      }
      await transcript.receive({ type: "session.closed" });
    }
    expect((await w.db.query("SELECT * FROM learning_sources")).rows).toEqual(
      [],
    );
  } finally {
    await w.close();
  }
});
it("keeps the earliest subsystem deadline when learning and call cleanup reschedule concurrently", async () => {
  const values = new Map<string, number>();
  const alarms: number[] = [];
  const scheduler = new WorkspaceScheduler({
    get: async <T>(key: string) => values.get(key) as T | undefined,
    put: async (key, value) => {
      values.set(key, value);
    },
    delete: async (key) => values.delete(key),
    setAlarm: async (when) => {
      alarms.push(when);
    },
  });
  const now = Date.now();
  await Promise.all([
    scheduler.schedule("voice", now + 20000),
    scheduler.schedule("learning", now + 60000),
  ]);
  expect(alarms.at(-1)).toBe(now + 20000);
  await scheduler.schedule("voice", now + 5000);
  expect(alarms.at(-1)).toBe(now + 5000);
  await scheduler.consumed("voice");
  await scheduler.arm();
  expect(alarms.at(-1)).toBe(now + 60000);
});
