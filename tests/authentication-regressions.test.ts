import { describe, expect, it, vi } from "vitest";
import { z } from "zod";
import { authentication } from "./helpers/authentication";
import { workspace } from "./helpers/workspace";
import { createApp } from "../apps/api/src/server";
import worker from "../apps/api/src/worker";

const origin = "https://app.example.test";
describe("Authentication review regressions", () => {
  it("disables every HTTP spelling of the unsafe OTP checker without consuming attempts", async () => {
    const a = await authentication(origin);
    try {
      const email = "checker@example.test";
      await a.auth.api.sendVerificationOTP({
        body: { email, type: "sign-in" },
      });
      const before = a.database.prepare("SELECT * FROM verification").all();
      const paths = [
        "/auth/email-otp/check-verification-otp",
        "/auth/email-otp/check-verification-otp?x=1",
        "/auth/email-otp/check-verification-otp/",
        "/auth/email-otp/./check-verification-otp",
        "/auth/email-otp/%2e/check-verification-otp",
        "/auth/email-otp/%63heck-verification-otp",
        "/auth/email-otp%2fcheck-verification-otp",
        "/auth/email-otp/%2563heck-verification-otp",
        "/auth//email-otp/check-verification-otp",
      ];
      for (const handler of [a.auth.handler, a.service.handler]) {
        const responses = await Promise.all(
          Array.from({ length: 20 }, (_, i) =>
            handler(
              new Request(origin + paths[i % paths.length], {
                method: "POST",
                headers: {
                  Origin: origin,
                  "Content-Type": "application/json",
                  "cf-connecting-ip": `192.0.2.${i + 1}`,
                },
                body: JSON.stringify({
                  email,
                  type: "sign-in",
                  otp: "invalid",
                }),
              }),
            ),
          ),
        );
        expect(responses.every((response) => response.status === 404)).toBe(
          true,
        );
        expect(a.database.prepare("SELECT * FROM verification").all()).toEqual(
          before,
        );
      }
      const code = z.string().parse(a.codes.get(email));
      for (let i = 0; i < 5; i++) {
        await expect(
          a.auth.api.signInEmailOTP({
            body: { email, otp: code === "000000" ? "111111" : "000000" },
          }),
        ).rejects.toThrow();
      }
      await expect(
        a.auth.api.signInEmailOTP({ body: { email, otp: code } }),
      ).rejects.toThrow();
      expect(a.database.prepare("SELECT * FROM session").all()).toHaveLength(0);
      const fresh = "fresh@example.test";
      await a.auth.api.sendVerificationOTP({
        body: { email: fresh, type: "sign-in" },
      });
      const attempts = await Promise.allSettled(
        Array.from({ length: 10 }, () =>
          a.auth.api.signInEmailOTP({
            body: { email: fresh, otp: z.string().parse(a.codes.get(fresh)) },
          }),
        ),
      );
      expect(
        attempts.filter((attempt) => attempt.status === "fulfilled"),
      ).toHaveLength(1);
      expect(a.database.prepare("SELECT * FROM session").all()).toHaveLength(1);
    } finally {
      a.close();
    }
  });

  it("returns renewed browser cookies from both session and business API reads", async () => {
    const a = await authentication(origin);
    const w = await workspace();
    try {
      const email = "renew@example.test";
      await a.auth.api.sendVerificationOTP({
        body: { email, type: "sign-in" },
      });
      const login = await a.auth.handler(
        new Request(origin + "/auth/sign-in/email-otp", {
          method: "POST",
          headers: { Origin: origin, "Content-Type": "application/json" },
          body: JSON.stringify({ email, otp: a.codes.get(email) }),
        }),
      );
      expect(login.status).toBe(200);
      const cookie = login.headers
        .getSetCookie()
        .map((value) => value.split(";")[0])
        .join("; ");
      const app = createApp({
        db: w.db,
        env: { WEB_ORIGIN: origin },
        authenticate: a.service.authenticate,
        publicUrl: origin,
      });
      for (const path of ["/auth/session", "/api/businesses"]) {
        const aged = Date.now() + 6 * 86400_000 - 60_000;
        a.database
          .prepare("UPDATE session SET expiresAt = ?")
          .run(new Date(aged).toISOString());
        const request = new Request(origin + path, {
          headers: { Cookie: cookie },
        });
        const response = path.startsWith("/auth/")
          ? await a.service.handler(request)
          : await app.fetch(request);
        expect(response.status).toBe(200);
        expect(response.headers.get("Cache-Control")).toBe("no-store");
        expect(response.headers.get("Set-Cookie")).toMatch(
          /session_token=.*HttpOnly/i,
        );
        expect(response.headers.get("Set-Cookie")).toMatch(/Secure/i);
        const stored = z
          .object({ expiresAt: z.coerce.date() })
          .parse(a.database.prepare("SELECT expiresAt FROM session").get());
        expect(stored.expiresAt.getTime()).toBeGreaterThan(aged);
      }
    } finally {
      a.close();
      await w.close();
    }
  });

  it("routes Gmail callbacks through the API and keeps ordinary pages on assets", async () => {
    const assets = vi.fn(async () => new Response("SPA"));
    const unexpected = () => {
      throw new Error("Unexpected database access");
    };
    const pending: Promise<unknown>[] = [];
    const env = {
      HYPERDRIVE: {
        connectionString: "postgresql://unused:unused@127.0.0.1:1/unused",
      },
      AUTH_DB: {
        prepare: unexpected,
        batch: unexpected,
        exec: unexpected,
        dump: unexpected,
        withSession: unexpected,
      },
      AUTH_SECRET: "only-for-isolated-tests-never-production-123456",
      AUTH_EMAIL_FROM: "test@example.test",
      EMAIL: { send: unexpected },
      ASSETS: { fetch: assets },
      WEB_ORIGIN: origin,
      PUBLIC_URL: origin,
    };
    const ctx = {
      waitUntil: (promise: Promise<unknown>) => {
        pending.push(promise);
      },
    };
    const callback = await worker.fetch(
      new Request(origin + "/oauth/google/callback?code=forged&state=forged"),
      env,
      ctx,
    );
    expect(callback.status).toBe(400);
    expect(assets).not.toHaveBeenCalled();
    expect(
      await (await worker.fetch(new Request(origin + "/"), env, ctx)).text(),
    ).toBe("SPA");
    expect(assets).toHaveBeenCalledOnce();
    await Promise.all(pending);
  });
});
