import { learningMigration } from "../packages/db/src/workspace-migrations";
import { DatabaseSync } from "node:sqlite";
import { expect, it, vi } from "vitest";
import { z } from "zod";
import { cloudflareSchema } from "../packages/db/src/cloudflare-schema";
import { workspaceDatabase } from "../apps/api/src/sqlite-database";
import { createApp } from "../apps/api/src/server";
import { encrypt } from "../apps/api/src/providers";
import { assertMailboxCurrent, mailboxToken } from "../apps/api/src/gmail";

it("uses SQLite consent generations for Gmail reads, imports, refresh and reconnect fencing", async () => {
  const sqlite = new DatabaseSync(":memory:");
  const bid = crypto.randomUUID();
  sqlite.exec(cloudflareSchema(bid));
  sqlite.exec(learningMigration(bid));
  sqlite
    .prepare(
      "INSERT INTO businesses(id,name,country,currency) VALUES(?,?,'IE','EUR')",
    )
    .run(bid, "Fixture business");
  const db = workspaceDatabase(
    {
      execute: (sql, values) => sqlite.prepare(sql).all(...values),
      transaction: async (run) => run(),
    },
    bid,
  );
  const key = btoa(String.fromCharCode(...new Uint8Array(32).fill(7)));
  const env = {
    TOKEN_KEY: key,
    GOOGLE_CLIENT_ID: "fixture",
    GOOGLE_CLIENT_SECRET: "fixture",
  };
  async function connect(expired: boolean) {
    const tokens = await encrypt(
      {
        access_token: "fixture-access",
        refresh_token: "fixture-refresh",
        expires_at: Date.now() + (expired ? -60000 : 3600000),
        scope: "https://www.googleapis.com/auth/gmail.readonly",
      },
      key,
    );
    sqlite
      .prepare(
        "INSERT INTO connections(business_id,provider,encrypted_tokens,external_id) VALUES(?,'google',?,'fixture@example.test') ON CONFLICT(business_id,provider) DO UPDATE SET encrypted_tokens=excluded.encrypted_tokens,generation=excluded.generation",
      )
      .run(bid, tokens);
  }
  const app = createApp({
    db,
    env,
    publicUrl: "https://fixture.test",
    principal: { userId: "owner", businessId: bid, role: "owner" },
    authenticate: async () => "owner",
  });
  const request = (path: string, method = "GET") =>
    app.request("https://fixture.test" + path, {
      method,
      headers: { Authorization: "Bearer fixture" },
    });
  const provider = vi
    .spyOn(globalThis, "fetch")
    .mockImplementation(async (url) =>
      Response.json(
        String(url).includes("oauth2.googleapis.com")
          ? { access_token: "refreshed", expires_in: 3600 }
          : String(url).includes("/messages?")
            ? { messages: [{ id: "message1" }] }
            : {
                id: "message1",
                snippet: "Fixture",
                payload: {
                  headers: [{ name: "Subject", value: "Fixture job" }],
                },
              },
      ),
    );
  try {
    await connect(true);
    const before = await mailboxToken(db, bid, env);
    expect(before.generation).toMatch(/^[0-9a-f]{32}$/);
    expect(before.token).toBe("refreshed");
    expect((await request("/api/gmail/messages")).status).toBe(200);
    const one = await request("/api/gmail/messages/message1/import", "POST");
    const two = await request("/api/gmail/messages/message1/import", "POST");
    expect(one.status).toBe(201);
    expect(two.status).toBe(201);
    expect(z.object({ id: z.string() }).parse(await one.json()).id).toBe(
      z.object({ id: z.string() }).parse(await two.json()).id,
    );
    await assertMailboxCurrent(db, bid, before.generation);
    await connect(false);
    await expect(
      assertMailboxCurrent(db, bid, before.generation),
    ).rejects.toMatchObject({ status: 409 });
    // Existing UUID rows remain valid without a database migration.
    sqlite
      .prepare("UPDATE connections SET generation=?")
      .run(crypto.randomUUID());
    const legacy = await mailboxToken(db, bid, env);
    await assertMailboxCurrent(db, bid, legacy.generation);
    expect((await request("/api/connections/google", "DELETE")).status).toBe(
      200,
    );
    await expect(
      assertMailboxCurrent(db, bid, legacy.generation),
    ).rejects.toMatchObject({ status: 409 });
  } finally {
    provider.mockRestore();
    sqlite.close();
  }
});
