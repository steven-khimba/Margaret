import { describe, it, expect } from "vitest";
import { z } from "zod";
import { authentication } from "./helpers/authentication";
import { workspace } from "./helpers/workspace";
import { createAuth } from "../apps/api/src/auth";
import { createApp } from "../apps/api/src/server";
const origin = "http://127.0.0.1:5190";
const tokenSchema = z.object({
  token: z.string(),
  user: z.object({ id: z.string() }),
});
const codeSchema = z.object({ url: z.string() });
const hash = async (s: string) =>
  Buffer.from(
    await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s)),
  ).toString("base64url");
describe("Required Cloudflare authentication", () => {
  it("starts all three social providers with bound state and rejects fabricated callbacks", async () => {
    const a = await authentication(origin, {
      APPLE_CLIENT_ID: "test.apple",
      APPLE_CLIENT_SECRET: "test-secret",
      LOGIN_GOOGLE_CLIENT_ID: "test.google",
      LOGIN_GOOGLE_CLIENT_SECRET: "test-secret",
      MICROSOFT_CLIENT_ID: "test.microsoft",
      MICROSOFT_CLIENT_SECRET: "test-secret",
    });
    try {
      for (const [provider, host] of [
        ["apple", "appleid.apple.com"],
        ["google", "accounts.google.com"],
        ["microsoft", "login.microsoftonline.com"],
      ]) {
        const response = await a.service.handler(
          new Request(
            origin +
              `/auth/native/start?provider=${provider}&state=${"s".repeat(32)}&challenge=${"c".repeat(43)}`,
          ),
        );
        expect(response.status).toBe(302);
        const target = new URL(
          z.string().parse(response.headers.get("Location")),
        );
        expect(target.hostname).toBe(host);
        expect(target.searchParams.get("state")).toBeTruthy();
        expect(target.searchParams.get("redirect_uri")).toBe(
          origin + "/auth/callback/" + provider,
        );
        const callback = await a.service.handler(
          new Request(
            origin + `/auth/callback/${provider}?code=forged&state=forged`,
          ),
        );
        expect(callback.status).toBe(302);
        expect(callback.headers.get("Location")).toContain("error=");
        expect(a.database.prepare("SELECT * FROM session").all()).toHaveLength(
          0,
        );
      }
    } finally {
      a.close();
    }
  });
  it("keeps Apple state bound to a secure cross-site callback cookie", async () => {
    const a = await authentication("https://app.example.test", {
      APPLE_CLIENT_ID: "test.apple",
      APPLE_CLIENT_SECRET: "test-secret",
    });
    try {
      const response = await a.service.handler(
        new Request(
          `https://app.example.test/auth/native/start?provider=apple&state=${"s".repeat(32)}&challenge=${"c".repeat(43)}`,
        ),
      );
      expect(response.status).toBe(302);
      expect(response.headers.get("Set-Cookie")).toMatch(/SameSite=None/i);
      expect(response.headers.get("Set-Cookie")).toMatch(/Secure/i);
      expect(response.headers.get("Set-Cookie")).toMatch(/HttpOnly/i);
    } finally {
      a.close();
    }
  });
  it("requires the emailed code, hashes it at rest, rejects reuse, and revokes sign-out", async () => {
    const a = await authentication();
    try {
      const request = (path: string, body: unknown, token?: string) =>
        a.service.handler(
          new Request(origin + "/auth" + path, {
            method: "POST",
            headers: {
              Origin: origin,
              "Content-Type": "application/json",
              ...(token ? { Authorization: `Bearer ${token}` } : {}),
            },
            body: JSON.stringify(body),
          }),
        );
      expect(await a.service.authenticate(new Request(origin))).toBeNull();
      expect(
        (
          await request("/email-otp/send-verification-otp", {
            email: "owner@example.test",
            type: "sign-in",
          })
        ).status,
      ).toBe(200);
      const code = a.codes.get("owner@example.test");
      expect(code).toMatch(/^\d{6}$/);
      const stored = a.database.prepare("SELECT value FROM verification").all();
      expect(JSON.stringify(stored)).not.toContain(code);
      expect(
        (
          await request("/sign-in/email-otp", {
            email: "owner@example.test",
            otp: "invalid",
          })
        ).ok,
      ).toBe(false);
      const response = await request("/sign-in/email-otp", {
        email: "owner@example.test",
        otp: code,
      });
      expect(response.status).toBe(200);
      const session = tokenSchema.parse(await response.json());
      expect(
        await a.service.authenticate(
          new Request(origin, {
            headers: { Authorization: `Bearer ${session.token}` },
          }),
        ),
      ).toBe(session.user.id);
      expect(
        (
          await request("/sign-in/email-otp", {
            email: "owner@example.test",
            otp: code,
          })
        ).ok,
      ).toBe(false);
      await request("/sign-out", {}, session.token);
      expect(
        await a.service.authenticate(
          new Request(origin, {
            headers: { Authorization: `Bearer ${session.token}` },
          }),
        ),
      ).toBeNull();
    } finally {
      a.close();
    }
  });
  it("rejects wrong origin, expired codes, and excessive guesses", async () => {
    const a = await authentication();
    try {
      const post = (path: string, body: unknown, from = origin) =>
        a.service.handler(
          new Request(origin + "/auth" + path, {
            method: "POST",
            headers: { Origin: from, "Content-Type": "application/json" },
            body: JSON.stringify(body),
          }),
        );
      expect(
        (
          await post(
            "/email-otp/send-verification-otp",
            { email: "test@example.test", type: "sign-in" },
            "https://evil.test",
          )
        ).status,
      ).toBe(403);
      await a.auth.api.sendVerificationOTP({
        body: { email: "test@example.test", type: "sign-in" },
      });
      const code = z.string().parse(a.codes.get("test@example.test"));
      // Direct API calls isolate the per-code attempt counter from HTTP rate limiting.
      for (let i = 0; i < 5; i++) {
        await expect(
          a.auth.api.signInEmailOTP({
            body: {
              email: "test@example.test",
              otp: code === "000000" ? "111111" : "000000",
            },
          }),
        ).rejects.toThrow();
      }
      await expect(
        a.auth.api.signInEmailOTP({
          body: { email: "test@example.test", otp: code },
        }),
      ).rejects.toThrow();
      await a.auth.api.sendVerificationOTP({
        body: { email: "expired@example.test", type: "sign-in" },
      });
      a.database.prepare("UPDATE verification SET expiresAt=0").run();
      await expect(
        a.auth.api.signInEmailOTP({
          body: {
            email: "expired@example.test",
            otp: z.string().parse(a.codes.get("expired@example.test")),
          },
        }),
      ).rejects.toThrow();
    } finally {
      a.close();
    }
  });
  it("reports delivery failure instead of telling the user an email was sent", async () => {
    const a = await authentication();
    try {
      const unavailable = createAuth({
        database: a.database,
        origin,
        secret: "only-for-isolated-tests-never-production-123456",
        env: {},
        async sendCode() {
          throw new Error("Provider unavailable");
        },
      });
      const response = await unavailable.handler(
        new Request(origin + "/auth/email-otp/send-verification-otp", {
          method: "POST",
          headers: { Origin: origin, "Content-Type": "application/json" },
          body: JSON.stringify({
            email: "unavailable@example.test",
            type: "sign-in",
          }),
        }),
      );
      expect(response.status).toBe(500);
      expect(a.database.prepare("SELECT * FROM session").all()).toHaveLength(0);
    } finally {
      a.close();
    }
  });
  it("rate limits email delivery independently of code verification", async () => {
    const a = await authentication();
    try {
      const send = () =>
        a.service.handler(
          new Request(origin + "/auth/email-otp/send-verification-otp", {
            method: "POST",
            headers: {
              Origin: origin,
              "Content-Type": "application/json",
              "cf-connecting-ip": "192.0.2.10",
            },
            body: JSON.stringify({
              email: "limited@example.test",
              type: "sign-in",
            }),
          }),
        );
      for (let i = 0; i < 3; i++) {
        expect((await send()).status).toBe(200);
      }
      expect((await send()).status).toBe(429);
    } finally {
      a.close();
    }
  });
  it("binds native handoff to PKCE and consumes it once", async () => {
    const a = await authentication();
    try {
      await a.auth.api.sendVerificationOTP({
        body: { email: "native@example.test", type: "sign-in" },
      });
      const session = await a.auth.api.signInEmailOTP({
        body: {
          email: "native@example.test",
          otp: z.string().parse(a.codes.get("native@example.test")),
        },
      });
      const verifier = "a".repeat(64),
        state = "b".repeat(32);
      const post = (path: string, body: unknown, token?: string) =>
        a.service.handler(
          new Request(origin + "/auth/native/" + path, {
            method: "POST",
            headers: {
              Origin: origin,
              "Content-Type": "application/json",
              ...(token ? { Authorization: `Bearer ${token}` } : {}),
            },
            body: JSON.stringify(body),
          }),
        );
      expect(
        (await post("complete", { state, challenge: await hash(verifier) }))
          .status,
      ).toBe(401);
      const result = codeSchema.parse(
        await (
          await post(
            "complete",
            { state, challenge: await hash(verifier) },
            session.token,
          )
        ).json(),
      );
      const url = new URL(result.url),
        code = url.searchParams.get("code");
      expect(url.searchParams.get("state")).toBe(state);
      expect(url.href).not.toContain(session.token);
      expect(
        (await post("exchange", { code, verifier: "x".repeat(64) })).status,
      ).toBe(401);
      expect((await post("exchange", { code, verifier })).status).toBe(200);
      expect((await post("exchange", { code, verifier })).status).toBe(401);
      const expired = codeSchema.parse(
        await (
          await post(
            "complete",
            { state, challenge: await hash(verifier) },
            session.token,
          )
        ).json(),
      );
      a.database.prepare("UPDATE native_grant SET expires_at=0").run();
      expect(
        (
          await post("exchange", {
            code: new URL(expired.url).searchParams.get("code"),
            verifier,
          })
        ).status,
      ).toBe(401);
    } finally {
      a.close();
    }
  });
  it("denies anonymous and foreign-business requests even in local mode", async () => {
    const w = await workspace();
    const a = await authentication();
    try {
      const app = createApp({
        db: w.db,
        local: true,
        env: {},
        publicUrl: origin,
        authenticate: a.service.authenticate,
        authHandler: a.service.handler,
      });
      expect((await app.request(origin + "/api/bootstrap")).status).toBe(401);
      await a.auth.api.sendVerificationOTP({
        body: { email: "other@example.test", type: "sign-in" },
      });
      const session = await a.auth.api.signInEmailOTP({
        body: {
          email: "other@example.test",
          otp: z.string().parse(a.codes.get("other@example.test")),
        },
      });
      expect(
        (
          await app.request(origin + "/api/bootstrap", {
            headers: {
              Authorization: `Bearer ${session.token}`,
              "X-Business-Id": "local-business",
            },
          })
        ).status,
      ).toBe(403);
      a.database.prepare("UPDATE session SET expiresAt=0").run();
      expect(
        (
          await app.request(origin + "/api/businesses", {
            headers: { Authorization: `Bearer ${session.token}` },
          })
        ).status,
      ).toBe(401);
    } finally {
      a.close();
      await w.close();
    }
  });
});
