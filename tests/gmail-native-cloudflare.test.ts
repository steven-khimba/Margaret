import { expect, it } from "vitest";
import { Response } from "miniflare";
import { z } from "zod";
import { cloudflareWorkspace } from "./helpers/cloudflare";
import { required } from "../packages/domain/src/required";

it("routes native Gmail through the private workspace, upgrades existing storage and fences another business", async () => {
  const runtime = await cloudflareWorkspace(
    async (request) =>
      Response.json(
        request.url.includes("oauth2.googleapis.com")
          ? {
              access_token: "fixture-access",
              refresh_token: "fixture-refresh",
              expires_in: 3600,
              scope: "https://www.googleapis.com/auth/gmail.readonly",
            }
          : { emailAddress: "cloudflare@example.test" },
      ),
    {
      GOOGLE_CLIENT_ID: "fixture-client",
      GOOGLE_CLIENT_SECRET: "fixture-secret",
      TOKEN_KEY: btoa(String.fromCharCode(...new Uint8Array(32).fill(7))),
    },
  );
  try {
    const account = await runtime.login();
    const business = z.object({ id: z.string() }).parse(
      await (
        await account.request("/api/businesses", "POST", {
          name: "Mailbox fixture",
          country: "IE",
        })
      ).json(),
    ).id;
    const request = (path: string, method = "GET", body?: unknown) =>
      account.request(path, method, body, business);
    expect((await request("/api/connections/google")).status).toBe(200);
    const storage = await runtime.mf.unsafeGetDurableObjectStorage(
      "margaret-test",
      "BusinessWorkspace",
      { name: business },
    );
    await storage.exec("ALTER TABLE oauth_pending DROP COLUMN browser_started");
    await storage.exec("ALTER TABLE oauth_pending DROP COLUMN client");
    const attempt = z.object({ url: z.string(), state: z.string() }).parse(
      await (
        await request("/api/connections/google/connect", "POST", {
          client: "ios",
        })
      ).json(),
    );
    expect(attempt.state.startsWith(business + ".")).toBe(true);
    const launch = await runtime.mf.dispatchFetch(attempt.url, {
      redirect: "manual",
    });
    expect(launch.status).toBe(302);
    const cookie =
      required(launch.headers.get("set-cookie")).split(";")[0] ?? "";
    const result = await runtime.mf.dispatchFetch(
      runtime.origin +
        "/oauth/google/callback?state=" +
        attempt.state +
        "&code=fixture",
      { headers: { Cookie: cookie }, redirect: "manual" },
    );
    expect(result.status).toBe(302);
    expect(required(result.headers.get("location"))).toContain(
      "result=connected",
    );
    expect(await (await request("/api/connections/google")).json()).toEqual({
      available: true,
      connected: true,
      email: "cloudflare@example.test",
    });
    const other = await runtime.login();
    expect(
      (
        await other.request(
          "/api/connections/google",
          "GET",
          undefined,
          business,
        )
      ).status,
    ).toBe(403);
    await request("/api/connections/google", "DELETE");
    expect(
      await (await request("/api/connections/google")).json(),
    ).toMatchObject({ connected: false, email: null });
  } finally {
    await runtime.close();
  }
}, 60000);
