import { afterEach, expect, it, vi } from "vitest";
import { z } from "zod";
import { workspace } from "./helpers/workspace";
import { createApp } from "../apps/api/src/server";
import { resolveScope } from "../apps/api/src/learning-context";
import { recordSource } from "../apps/api/src/learning-sources";
import { processLearning } from "../apps/api/src/learning-engine";

const env = {
  OPENAI_API_KEY: "fixture",
  ENABLE_LEARNING: "true",
  LEARNING_MODE: "automatic",
};
const principal = {
  businessId: "local-business",
  userId: "local-owner",
  role: "owner",
} as const;
const replySchema = z.object({ conversationId: z.string() });
const historySchema = z.array(
  z.object({ id: z.string(), historical: z.number(), version: z.number() }),
);
const providerReply = () =>
  Response.json({
    output: [
      { content: [{ type: "output_text", text: "Scoped fixture reply" }] },
    ],
  });
afterEach(() => vi.restoreAllMocks());

it("rejects unbound and stale content before retrieval, recording or model requests", async () => {
  const w = await workspace(env);
  try {
    await w.request("/api/learning/settings", "PATCH", {
      enabled: true,
      generation: 1,
    });
    const a = await w.createJob(),
      b = await w.createJob();
    const old = {
      jobId: a.id,
      customerId: a.customer_id,
      contextVersion: a.context_version,
    };
    const provider = vi
      .spyOn(globalThis, "fetch")
      .mockImplementation(async () => providerReply());
    const submit = (context: unknown, suffix: string) =>
      Promise.all([
        w.request(
          "/api/assistant",
          "POST",
          { message: "A_PRIVATE: Keep it brief", context },
          { "Idempotency-Key": "chat-" + suffix },
        ),
        w.request(
          "/api/drafts",
          "POST",
          { instruction: "A_PRIVATE wording", kind: "customer_reply", context },
          { "Idempotency-Key": "draft-" + suffix },
        ),
        w.request("/api/memories", "POST", {
          body: "A_PRIVATE fact",
          kind: "fact",
          confirmed: true,
          context,
        }),
      ]);
    expect(
      (await submit({ jobId: a.id }, "unbound")).map((r) => r.status),
    ).toEqual([400, 400, 400]);
    expect(
      (
        await w.request(`/api/jobs/${a.id}/customer`, "POST", {
          customerId: b.customer_id,
          version: 1,
        })
      ).status,
    ).toBe(200);
    expect((await submit(old, "stale")).map((r) => r.status)).toEqual([
      409, 409, 409,
    ]);
    expect(
      (
        await w.request(`/api/jobs/${a.id}/notes`, "POST", {
          text: "A_PRIVATE",
          customerId: old.customerId,
          contextVersion: old.contextVersion,
        })
      ).status,
    ).toBe(409);
    expect(
      (
        await w.request(`/api/jobs/${a.id}/notes`, "POST", {
          text: "No identity",
        })
      ).status,
    ).toBe(409);
    // Returning to the original customer must not validate an old generation.
    await w.request(`/api/jobs/${a.id}/customer`, "POST", {
      customerId: a.customer_id,
      version: 2,
    });
    expect((await submit(old, "old-generation")).map((r) => r.status)).toEqual([
      409, 409, 409,
    ]);
    expect(provider).not.toHaveBeenCalled();
    expect((await w.db.query("SELECT id FROM learning_sources")).rows).toEqual(
      [],
    );
    expect((await w.db.query("SELECT id FROM memories")).rows).toEqual([]);
    expect(
      (
        await w.request(`/api/jobs/${a.id}/notes`, "POST", {
          text: "New current note",
          customerId: a.customer_id,
          contextVersion: 3,
        })
      ).status,
    ).toBe(201);
  } finally {
    await w.close();
  }
});

it("recovers failed chats with the same key, one owner turn and bounded concurrent attempts", async () => {
  const w = await workspace(env);
  try {
    let finish: (response: Response) => void = () => {
      throw new Error("No provider request");
    };
    const pending = new Promise<Response>((resolve) => {
      finish = resolve;
    });
    const provider = vi
      .spyOn(globalThis, "fetch")
      .mockResolvedValueOnce(new Response("", { status: 503 }))
      .mockImplementationOnce(() => pending);
    const ask = () =>
      w.request(
        "/api/assistant",
        "POST",
        { message: "Help me plan", context: {} },
        { "Idempotency-Key": "recover-chat" },
      );
    expect((await ask()).status).toBe(503);
    const retry = ask();
    await vi.waitFor(() => expect(provider).toHaveBeenCalledTimes(2));
    expect((await ask()).status).toBe(409);
    finish(providerReply());
    expect((await retry).status).toBe(200);
    expect((await ask()).status).toBe(200);
    expect(provider).toHaveBeenCalledTimes(2);
    expect(
      (
        await w.db.query(
          "SELECT speaker FROM conversation_items ORDER BY created_at",
        )
      ).rows
        .map((r) => r.speaker)
        .sort(),
    ).toEqual(["assistant", "owner"]);
    expect(
      (await w.db.query("SELECT id FROM conversations")).rows,
    ).toHaveLength(1);
    expect(
      (await w.db.query("SELECT id FROM usage_ledger WHERE kind='ai_tasks'"))
        .rows,
    ).toHaveLength(2);
    const payload = String(provider.mock.calls[1]?.[1]?.body);
    expect(payload.match(/Help me plan/g)).toHaveLength(1);
  } finally {
    await w.close();
  }
});

it("recovers failed drafts without creating duplicate drafts and counts each attempt", async () => {
  const w = await workspace(env);
  try {
    const provider = vi
      .spyOn(globalThis, "fetch")
      .mockResolvedValueOnce(new Response("", { status: 503 }))
      .mockImplementation(async () => providerReply());
    const ask = () =>
      w.request(
        "/api/drafts",
        "POST",
        { instruction: "Plan the week", kind: "planning_note", context: {} },
        { "Idempotency-Key": "recover-draft" },
      );
    expect((await ask()).status).toBe(503);
    expect((await ask()).status).toBe(200);
    expect((await ask()).status).toBe(200);
    expect(provider).toHaveBeenCalledTimes(2);
    expect(
      (await w.db.query("SELECT id FROM generated_drafts")).rows,
    ).toHaveLength(1);
    expect(
      (await w.db.query("SELECT id FROM usage_ledger WHERE kind='ai_tasks'"))
        .rows,
    ).toHaveLength(2);
  } finally {
    await w.close();
  }
});

it.each(["assistant", "drafts"])(
  "keeps the task cap enforced when retrying a failed %s operation",
  async (path) => {
    const w = await workspace({ ...env, AI_TASK_CAP: "1" });
    try {
      const provider = vi
        .spyOn(globalThis, "fetch")
        .mockResolvedValue(new Response("", { status: 503 }));
      const body =
        path === "assistant"
          ? { message: "Help", context: {} }
          : { instruction: "Plan", kind: "planning_note", context: {} };
      const ask = () =>
        w.request("/api/" + path, "POST", body, {
          "Idempotency-Key": "capped-retry",
        });
      expect((await ask()).status).toBe(503);
      expect((await ask()).status).toBe(403);
      expect(provider).toHaveBeenCalledTimes(1);
    } finally {
      await w.close();
    }
  },
);

it.each(["fact", "procedure"])(
  "does not treat an unrelated confirmed %s as a competing preference",
  async (kind) => {
    const w = await workspace(env);
    try {
      await w.request("/api/learning/settings", "PATCH", {
        enabled: true,
        generation: 1,
      });
      await w.request("/api/memories", "POST", {
        kind,
        body: "The business is based in Dublin",
        confirmed: true,
      });
      const scope = await resolveScope(w.db, principal, {});
      await recordSource(w.db, principal, scope, {
        key: "new-preference",
        group: "new-preference",
        body: "Keep it brief",
      });
      await processLearning(
        w.db,
        principal.businessId,
        env,
        Date.now() + 120000,
        async () => [
          {
            category: "detail",
            value: "brief",
            evidence: "Keep it brief",
            explicit: true,
            correction: false,
          },
        ],
      );
      expect(
        (
          await w.db.query(
            "SELECT status FROM memories WHERE category='detail'",
          )
        ).rows[0]?.status,
      ).toBe("learned");
      expect(
        (await w.db.query("SELECT status FROM memories WHERE kind=$1", [kind]))
          .rows[0]?.status,
      ).toBe("confirmed");
    } finally {
      await w.close();
    }
  },
);

it("keeps relinked job conversations discoverable only in their original customer history", async () => {
  const w = await workspace(env);
  try {
    vi.spyOn(globalThis, "fetch").mockImplementation(async () =>
      providerReply(),
    );
    const a = await w.createJob(),
      b = await w.createJob();
    const context = {
      jobId: a.id,
      customerId: a.customer_id,
      contextVersion: a.context_version,
    };
    const reply = replySchema.parse(
      await (
        await w.request(
          "/api/assistant",
          "POST",
          { message: "Original customer conversation", context },
          { "Idempotency-Key": "historical" },
        )
      ).json(),
    );
    await w.request(`/api/jobs/${a.id}/customer`, "POST", {
      customerId: b.customer_id,
      version: 1,
    });
    const old = historySchema.parse(
      await (
        await w.request("/api/conversations?customerId=" + a.customer_id)
      ).json(),
    );
    expect(old).toEqual([
      expect.objectContaining({ id: reply.conversationId, historical: 1 }),
    ]);
    expect(
      historySchema.parse(
        await (await w.request("/api/conversations?jobId=" + a.id)).json(),
      ),
    ).toEqual([]);
    expect(
      historySchema.parse(
        await (
          await w.request("/api/conversations?customerId=" + b.customer_id)
        ).json(),
      ),
    ).toEqual([]);
    const detail = z
      .object({ historical: z.number() })
      .parse(
        await (
          await w.request("/api/conversations/" + reply.conversationId)
        ).json(),
      );
    expect(detail.historical).toBe(1);
    expect(
      (
        await w.request(
          "/api/assistant",
          "POST",
          {
            message: "Continue",
            conversationId: reply.conversationId,
            context: { customerId: a.customer_id },
          },
          { "Idempotency-Key": "historical-continue" },
        )
      ).status,
    ).toBe(409);
    expect(
      (
        await w.request(
          "/api/conversations/" + reply.conversationId,
          "DELETE",
          { version: 1 },
        )
      ).status,
    ).toBe(200);
    expect(
      (await w.request("/api/conversations/" + reply.conversationId)).status,
    ).toBe(404);
  } finally {
    await w.close();
  }
});

it("lets admins read and delete their own conversations without accessing another author's history", async () => {
  const w = await workspace(env);
  try {
    vi.spyOn(globalThis, "fetch").mockImplementation(async () =>
      providerReply(),
    );
    await w.pg.exec(
      "INSERT INTO memberships VALUES('local-business','admin-a','admin'),('local-business','admin-b','admin'),('local-business','crew','crew')",
    );
    const asUser = (user: string) => {
      const app = createApp({
        db: w.db,
        local: true,
        authenticate: async () => user,
        env,
        publicUrl: "http://localhost",
      });
      return (path: string, method = "GET", body?: unknown) =>
        app.request("http://localhost" + path, {
          method,
          headers: {
            Authorization: "Bearer fixture",
            "Content-Type": "application/json",
            "Idempotency-Key": "admin-chat",
          },
          ...(body ? { body: JSON.stringify(body) } : {}),
        });
    };
    const admin = asUser("admin-a"),
      other = asUser("admin-b"),
      crew = asUser("crew");
    const reply = replySchema.parse(
      await (
        await admin("/api/assistant", "POST", { message: "My conversation" })
      ).json(),
    );
    const path = "/api/conversations/" + reply.conversationId;
    expect((await admin(path)).status).toBe(200);
    expect(
      historySchema.parse(await (await admin("/api/conversations")).json()),
    ).toHaveLength(1);
    expect((await other(path)).status).toBe(404);
    expect((await other(path, "DELETE", { version: 1 })).status).toBe(409);
    expect((await w.request(path)).status).toBe(404);
    expect((await crew("/api/conversations")).status).toBe(403);
    expect(
      (await admin(path, "DELETE", { version: 1, removeMemories: true }))
        .status,
    ).toBe(403);
    expect((await admin(path, "DELETE", { version: 1 })).status).toBe(200);
    expect((await w.db.query("SELECT id FROM conversations")).rows).toEqual([]);
  } finally {
    await w.close();
  }
});
