import { afterAll, beforeAll, it, expect, vi } from "vitest";
import { z } from "zod";
import { required } from "../packages/domain/src/required";
import { workspace } from "./helpers/workspace";
let w: Awaited<ReturnType<typeof workspace>>;
const env = {
  GOOGLE_CLIENT_ID: "test-client",
  GOOGLE_CLIENT_SECRET: "test-secret",
  GOOGLE_TEST_MAILBOX: "owner@example.test",
  TOKEN_KEY: btoa(String.fromCharCode(...new Uint8Array(32).fill(7))),
};
beforeAll(async () => {
  w = await workspace(env);
}, 30000);
afterAll(async () => w.close());
async function start(headers: Record<string, string> = {}) {
  const response = await w.request(
    "/api/connections/google/connect",
    "POST",
    undefined,
    headers,
  );
  expect(response.status).toBe(200);
  const url = new URL(
    z.object({ url: z.string() }).parse(await response.json()).url,
  );
  return {
    state: required(url.searchParams.get("state")),
    cookie: required(response.headers.get("set-cookie")).split(";")[0] ?? "",
  };
}
function callback(flow: Awaited<ReturnType<typeof start>>) {
  return w.app.request(
    "http://localhost/oauth/google/callback?state=" +
      flow.state +
      "&code=test-code",
    { headers: { Cookie: flow.cookie } },
  );
}
function mockGoogle(pause?: {
  at: "token" | "profile";
  entered: () => void;
  wait: Promise<void>;
}) {
  return vi.spyOn(globalThis, "fetch").mockImplementation(async (url) => {
    const token = String(url).includes("oauth2.googleapis.com");
    if (pause && pause.at === (token ? "token" : "profile")) {
      pause.entered();
      await pause.wait;
    }
    return Response.json(
      token
        ? {
            access_token: "test-access",
            refresh_token: "test-refresh",
            expires_in: 3600,
            scope: "https://www.googleapis.com/auth/gmail.readonly",
          }
        : { emailAddress: "owner@example.test" },
    );
  });
}
function barrier() {
  let release: () => void = () => {
    throw new Error("Barrier not initialised");
  };
  const promise = new Promise<void>((resolve) => {
    release = resolve;
  });
  return { promise, release: () => release() };
}
it("disconnect cancels a consent flow that has not returned yet", async () => {
  const flow = await start();
  await w.request("/api/connections/google", "DELETE");
  const provider = mockGoogle();
  try {
    expect((await callback(flow)).status).toBe(400);
    expect(provider).not.toHaveBeenCalled();
    expect((await w.db.query("SELECT * FROM connections")).rows).toHaveLength(
      0,
    );
  } finally {
    provider.mockRestore();
  }
});
it.each(["token", "profile"] as const)(
  "disconnect fences a callback paused at its %s request",
  async (at) => {
    const flow = await start(),
      entered = barrier(),
      resume = barrier();
    const provider = mockGoogle({
      at,
      entered: entered.release,
      wait: resume.promise,
    });
    try {
      const pending = Promise.resolve(callback(flow));
      await entered.promise;
      expect(
        (await w.request("/api/connections/google", "DELETE")).status,
      ).toBe(200);
      const auditBefore = (
        await w.db.query("SELECT * FROM audit WHERE kind='google.connected'")
      ).rows.length;
      resume.release();
      expect((await pending).status).toBe(400);
      expect((await w.db.query("SELECT * FROM connections")).rows).toHaveLength(
        0,
      );
      expect(
        (await w.db.query("SELECT * FROM audit WHERE kind='google.connected'"))
          .rows.length,
      ).toBe(auditBefore);
    } finally {
      resume.release();
      provider.mockRestore();
    }
  },
);
it("a stale callback response cannot clear a fresh consent cookie", async () => {
  const old = await start(),
    entered = barrier(),
    resume = barrier(),
    provider = mockGoogle({
      at: "token",
      entered: entered.release,
      wait: resume.promise,
    });
  try {
    const pending = Promise.resolve(callback(old));
    await entered.promise;
    await w.request("/api/connections/google", "DELETE");
    const fresh = await start();
    resume.release();
    const stale = await pending;
    expect(stale.status).toBe(400);
    const freshCookieName = required(fresh.cookie.split("=")[0]);
    expect(stale.headers.get("set-cookie") || "").not.toContain(
      freshCookieName + "=",
    );
    expect((await callback(fresh)).status).toBe(302);
  } finally {
    resume.release();
    provider.mockRestore();
    await w.request("/api/connections/google", "DELETE");
  }
});
it("callback rechecks owner authority after the provider round trip", async () => {
  const flow = await start(),
    entered = barrier(),
    resume = barrier();
  const provider = mockGoogle({
    at: "profile",
    entered: entered.release,
    wait: resume.promise,
  });
  try {
    const pending = Promise.resolve(callback(flow));
    await entered.promise;
    await w.db.query(
      "UPDATE memberships SET role='admin' WHERE user_id='local-owner'",
    );
    resume.release();
    expect((await pending).status).toBe(403);
    expect((await w.db.query("SELECT * FROM connections")).rows).toHaveLength(
      0,
    );
  } finally {
    resume.release();
    provider.mockRestore();
    await w.db.query(
      "UPDATE memberships SET role='owner' WHERE user_id='local-owner'",
    );
  }
});
it("fresh consent after disconnect succeeds, remains one-shot and does not cancel another business", async () => {
  await w.db.query(
    "INSERT INTO memberships VALUES('other-business','local-owner','owner')",
  );
  const other = await start({ "X-Business-Id": "other-business" });
  await w.request("/api/connections/google", "DELETE");
  const fresh = await start(),
    provider = mockGoogle();
  try {
    expect((await callback(fresh)).status).toBe(302);
    expect((await callback(fresh)).status).toBe(400);
    expect((await callback(other)).status).toBe(302);
    expect((await w.db.query("SELECT * FROM connections")).rows).toHaveLength(
      2,
    );
  } finally {
    provider.mockRestore();
  }
});

it("fresh consent rotates the generation even when replacing the same mailbox", async () => {
  const provider = mockGoogle();
  const generation = z.object({ generation: z.string().uuid() });
  const current = async () =>
    generation.parse(
      (
        await w.db.query(
          "SELECT generation FROM connections WHERE business_id='local-business' AND provider='google'",
        )
      ).rows[0],
    ).generation;
  try {
    expect((await callback(await start())).status).toBe(302);
    const first = await current();
    expect((await callback(await start())).status).toBe(302);
    expect(await current()).not.toBe(first);
  } finally {
    provider.mockRestore();
  }
});

const granted = {
  access_token: "test-access",
  refresh_token: "test-refresh",
  scope: "https://www.googleapis.com/auth/gmail.readonly",
  expires_in: 3600,
};
it.each([
  {
    name: "missing refresh token",
    body: { ...granted, refresh_token: undefined },
  },
  {
    name: "missing access token",
    body: { ...granted, access_token: undefined },
  },
  { name: "missing scope", body: { ...granted, scope: undefined } },
  { name: "empty refresh token", body: { ...granted, refresh_token: "" } },
  { name: "insufficient scope", body: { ...granted, scope: "openid" } },
])("preserves reconnect guidance for $name", async ({ body }) => {
  await w.request("/api/connections/google", "DELETE");
  const flow = await start();
  const provider = vi
    .spyOn(globalThis, "fetch")
    .mockResolvedValue(Response.json(body));
  try {
    const response = await callback(flow);
    expect(response.status).toBe(400);
    expect(await response.json()).toEqual({
      error:
        "Gmail read access was not granted. Reconnect and approve the requested access.",
    });
    expect(provider).toHaveBeenCalledTimes(1);
    expect(
      (
        await w.db.query(
          "SELECT * FROM connections WHERE business_id='local-business'",
        )
      ).rows,
    ).toHaveLength(0);
  } finally {
    provider.mockRestore();
  }
});
it.each([
  {
    name: "invalid JSON",
    response: () => new Response("invalid json", { status: 200 }),
  },
  {
    name: "wrong token type",
    response: () => Response.json({ ...granted, refresh_token: 123 }),
  },
  {
    name: "invalid expiry",
    response: () => Response.json({ ...granted, expires_in: -1 }),
  },
  { name: "wrong payload shape", response: () => Response.json([]) },
])(
  "classifies $name as an upstream failure",
  async ({ response: providerResponse }) => {
    await w.request("/api/connections/google", "DELETE");
    const flow = await start();
    const provider = vi
      .spyOn(globalThis, "fetch")
      .mockImplementation(async () => providerResponse());
    try {
      const response = await callback(flow);
      expect(response.status).toBe(503);
      expect(await response.json()).toEqual({
        error:
          "Google returned an invalid connection response. Start again from Settings.",
      });
      expect(provider).toHaveBeenCalledTimes(1);
      expect(
        (
          await w.db.query(
            "SELECT * FROM connections WHERE business_id='local-business'",
          )
        ).rows,
      ).toHaveLength(0);
    } finally {
      provider.mockRestore();
    }
  },
);
