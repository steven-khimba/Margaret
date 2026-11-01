import { z } from "zod";
import { migrationNames } from "../packages/db/src/migrations";
import { required } from "../packages/domain/src/required";
import { beforeAll, afterAll, it, expect, vi } from "vitest";
import { PGlite, type Transaction } from "@electric-sql/pglite";
import { readFile } from "node:fs/promises";
import { createApp } from "../apps/api/src/server";
import { decrypt } from "../apps/api/src/providers";
import type { Database } from "../packages/db/src/index";
let pg: PGlite;
let db: Database;
let app: ReturnType<typeof createApp>;
const key = btoa(String.fromCharCode(...new Uint8Array(32).fill(7)));
const adapt = (p: PGlite | Transaction): Database => ({
  query: (s, v) => p.query<Record<string, unknown>>(s, v),
  transaction: (fn) =>
    "transaction" in p
      ? p.transaction((t: Transaction) => fn(adapt(t)))
      : fn(adapt(p)),
});
beforeAll(async () => {
  pg = new PGlite();
  db = adapt(pg);
  for (const f of migrationNames) {
    await pg.exec(
      await readFile(
        new URL("../packages/db/migrations/" + f, import.meta.url),
        "utf8",
      ),
    );
  }
  await db.query(
    "INSERT INTO businesses(id,name,country,currency) VALUES('local-business','OAuth test','IE','EUR')",
  );
  await db.query(
    "INSERT INTO memberships VALUES('local-business','local-owner','owner')",
  );
  app = createApp({
    db,
    local: true,
    authenticate: async () => "local-owner",
    publicUrl: "http://localhost",
    env: {
      GOOGLE_CLIENT_ID: "client-test",
      GOOGLE_CLIENT_SECRET: "secret-test",
      GOOGLE_TEST_MAILBOX: "owner@example.test",
      TOKEN_KEY: key,
    },
  });
}, 30000);
afterAll(async () => {
  vi.restoreAllMocks();
  await pg.close();
});
it("binds the Google callback to browser state and encrypts tokens", async () => {
  const start = await app.request(
    "http://localhost/api/connections/google/connect",
    { method: "POST", headers: { Authorization: "Bearer test-fixture" } },
  );
  expect(start.status).toBe(200);
  const u = new URL((await start.json()).url);
  expect(u.searchParams.get("scope")).toBe(
    "https://www.googleapis.com/auth/gmail.readonly",
  );
  expect(u.searchParams.get("code_challenge_method")).toBe("S256");
  const state = required(u.searchParams.get("state"));
  const cookie = required(start.headers.get("set-cookie")).split(";")[0] ?? "";
  expect(
    (
      await app.request(
        "http://localhost/oauth/google/callback?state=" +
          state +
          "&code=code-test",
      )
    ).status,
  ).toBe(400);
  const provider = vi
    .spyOn(globalThis, "fetch")
    .mockImplementation(async (url) => {
      if (String(url).includes("oauth2.googleapis.com")) {
        return Response.json({
          access_token: "access-test",
          refresh_token: "refresh-test",
          expires_in: 3600,
          scope: "https://www.googleapis.com/auth/gmail.readonly",
        });
      }
      return Response.json({ emailAddress: "owner@example.test" });
    });
  try {
    const callback = await app.request(
      "http://localhost/oauth/google/callback?state=" +
        state +
        "&code=code-test",
      { headers: { Cookie: cookie } },
    );
    expect(callback.status).toBe(302);
    const row = (
      await db.query("SELECT * FROM connections WHERE provider='google'")
    ).rows[0];
    expect(required(row).encrypted_tokens).not.toContain("access-test");
    expect(
      z
        .object({ refresh_token: z.string() })
        .parse(
          await decrypt(z.string().parse(required(row).encrypted_tokens), key),
        ).refresh_token,
    ).toBe("refresh-test");
    expect(
      (
        await app.request(
          "http://localhost/oauth/google/callback?state=" +
            state +
            "&code=code-test",
          { headers: { Cookie: cookie } },
        )
      ).status,
    ).toBe(400);
  } finally {
    provider.mockRestore();
  }
});
it("lists metadata and imports a selected message exactly once", async () => {
  const provider = vi
    .spyOn(globalThis, "fetch")
    .mockImplementation(async (url) => {
      if (String(url).includes("/messages?")) {
        return Response.json({ messages: [{ id: "message1" }] });
      }
      return Response.json({
        id: "message1",
        threadId: "thread1",
        snippet: "Please quote for painting the hall.",
        payload: {
          headers: [
            { name: "From", value: "Test Customer <customer@example.test>" },
            { name: "Subject", value: "Painting enquiry" },
          ],
        },
      });
    });
  try {
    const list = await app.request("http://localhost/api/gmail/messages");
    expect(list.status).toBe(200);
    expect((await list.json()).messages[0].subject).toBe("Painting enquiry");
    const importMessage = () =>
      app.request("http://localhost/api/gmail/messages/message1/import", {
        method: "POST",
        headers: { Authorization: "Bearer test-fixture" },
      });
    const first = await (await importMessage()).json();
    const second = await (await importMessage()).json();
    expect(second.id).toBe(first.id);
    expect(first.email).toBe("customer@example.test");
    expect((await db.query("SELECT * FROM jobs")).rows).toHaveLength(1);
  } finally {
    provider.mockRestore();
  }
});
it("removes stored mailbox access and refuses further reads", async () => {
  expect(
    (
      await app.request("http://localhost/api/connections/google", {
        method: "DELETE",
        headers: { Authorization: "Bearer test-fixture" },
      })
    ).status,
  ).toBe(200);
  expect(
    (await app.request("http://localhost/api/gmail/messages")).status,
  ).toBe(503);
});
