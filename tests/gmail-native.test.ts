import { afterAll, beforeAll, expect, it, vi } from "vitest";
import { z } from "zod";
import { readFile } from "node:fs/promises";
import { workspace } from "./helpers/workspace";
import { required } from "../packages/domain/src/required";

let fixture: Awaited<ReturnType<typeof workspace>>;
const startRecord = z.object({ url: z.string(), state: z.string() });
beforeAll(async () => {
  fixture = await workspace({
    GOOGLE_CLIENT_ID: "fixture-client",
    GOOGLE_CLIENT_SECRET: "fixture-secret",
    TOKEN_KEY: btoa(String.fromCharCode(...new Uint8Array(32).fill(7))),
  });
  await fixture.pg.exec(
    await readFile(
      new URL("../packages/db/roles.sql", import.meta.url),
      "utf8",
    ),
  );
}, 30000);
afterAll(async () => {
  await fixture.close();
});

async function start() {
  const response = await fixture.request(
    "/api/connections/google/connect",
    "POST",
    { client: "ios" },
  );
  expect(response.status).toBe(200);
  expect(response.headers.get("set-cookie")).toBeNull();
  return startRecord.parse(await response.json());
}
async function launch(attempt: z.infer<typeof startRecord>) {
  const response = await fixture.app.request(attempt.url);
  expect(response.status).toBe(302);
  expect(response.headers.get("Cache-Control")).toBe("no-store");
  const google = new URL(required(response.headers.get("location")));
  expect(google.hostname).toBe("accounts.google.com");
  expect(google.searchParams.get("state")).toBe(attempt.state);
  expect(google.searchParams.get("code_challenge_method")).toBe("S256");
  return required(response.headers.get("set-cookie")).split(";")[0] ?? "";
}
function callback(state: string, cookie: string, query = "code=fixture") {
  return fixture.app.request(
    "http://localhost/oauth/google/callback?state=" + state + "&" + query,
    { headers: { Cookie: cookie } },
  );
}
function provider() {
  return vi.spyOn(globalThis, "fetch").mockImplementation(async (url) =>
    Response.json(
      String(url).includes("oauth2.googleapis.com")
        ? {
            access_token: "fixture-access",
            refresh_token: "fixture-refresh",
            expires_in: 3600,
            scope: "https://www.googleapis.com/auth/gmail.readonly",
          }
        : { emailAddress: "garden@example.test" },
    ),
  );
}

async function runtime(run: () => Promise<void>) {
  await fixture.pg.exec("SET ROLE margaret_runtime");
  try {
    await run();
  } finally {
    await fixture.pg.exec("RESET ROLE");
  }
}

it("launches once with the runtime role, verifies its cookie and returns a token-free native result", () =>
  runtime(async () => {
    const attempt = await start();
    expect((await callback(attempt.state, "")).status).toBe(400);
    const cookie = await launch(attempt);
    expect((await fixture.app.request(attempt.url)).status).toBe(400);
    expect((await callback(attempt.state, "")).status).toBe(400);
    const mock = provider();
    try {
      const response = await callback(attempt.state, cookie);
      const result = new URL(required(response.headers.get("location")));
      expect(result.protocol).toBe("ie.margaret.app:");
      expect(result.hostname).toBe("gmail");
      expect(Object.fromEntries(result.searchParams)).toEqual({
        state: attempt.state,
        result: "connected",
      });
      const status = await fixture.request("/api/connections/google");
      expect(await status.json()).toEqual({
        available: true,
        connected: true,
        email: "garden@example.test",
      });
      expect((await callback(attempt.state, cookie)).status).toBe(400);
    } finally {
      mock.mockRestore();
    }
  }));

it("returns a declined sign-in to the app and keeps the existing mailbox", async () => {
  const attempt = await start(),
    cookie = await launch(attempt);
  const response = await callback(attempt.state, cookie, "error=access_denied");
  expect(
    new URL(required(response.headers.get("location"))).searchParams.get(
      "result",
    ),
  ).toBe("cancelled");
  expect((await callback(attempt.state, cookie)).status).toBe(400);
  expect(
    await (await fixture.request("/api/connections/google")).json(),
  ).toMatchObject({ connected: true });
});

it("cancels only the caller's attempt and prevents a late callback restoring a disconnected mailbox", async () => {
  const first = await start(),
    second = await start();
  const firstCookie = await launch(first);
  expect(
    (
      await fixture.request("/api/connections/google/attempt", "DELETE", {
        state: first.state,
      })
    ).status,
  ).toBe(200);
  expect((await callback(first.state, firstCookie)).status).toBe(400);
  const secondCookie = await launch(second);
  await fixture.request("/api/connections/google", "DELETE");
  expect((await callback(second.state, secondCookie)).status).toBe(400);
  expect(
    await (await fixture.request("/api/connections/google")).json(),
  ).toEqual({ available: true, connected: false, email: null });
});

it("rejects expired launch links, removed owner membership and unsupported callback targets", async () => {
  const expired = await start();
  await fixture.db.query(
    "UPDATE oauth_pending SET expires_at=now()-interval '1 minute'",
  );
  expect((await fixture.app.request(expired.url)).status).toBe(400);
  expect(
    (
      await fixture.request("/api/connections/google/connect", "POST", {
        client: "ios",
        redirect: "https://elsewhere.test",
      })
    ).status,
  ).toBe(400);
  const attempt = await start();
  await fixture.db.query(
    "UPDATE memberships SET role='admin' WHERE user_id='local-owner'",
  );
  try {
    expect((await fixture.app.request(attempt.url)).status).toBe(403);
    for (const [path, method, body] of [
      ["/api/connections/google", "GET", undefined],
      ["/api/connections/google/connect", "POST", { client: "ios" }],
      ["/api/connections/google/attempt", "DELETE", { state: attempt.state }],
      ["/api/connections/google", "DELETE", undefined],
    ] as const) {
      expect((await fixture.request(path, method, body)).status).toBe(403);
    }
  } finally {
    await fixture.db.query(
      "UPDATE memberships SET role='owner' WHERE user_id='local-owner'",
    );
  }
});

it("cleans up a failed provider exchange and returns a bounded native failure", async () => {
  const attempt = await start(),
    cookie = await launch(attempt);
  const mock = vi
    .spyOn(globalThis, "fetch")
    .mockRejectedValue(new Error("provider failed"));
  try {
    const response = await callback(attempt.state, cookie);
    expect(
      new URL(required(response.headers.get("location"))).searchParams.get(
        "result",
      ),
    ).toBe("failed");
    expect((await callback(attempt.state, cookie)).status).toBe(400);
  } finally {
    mock.mockRestore();
  }
});
