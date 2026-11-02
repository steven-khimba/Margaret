import {
  Miniflare,
  convertV4MiniflareOptions,
  type V4FetchHandler,
} from "miniflare";
import { build } from "esbuild";
import { readFile } from "node:fs/promises";
import { z } from "zod";

export async function cloudflareWorkspace(
  outboundService?: V4FetchHandler,
  bindings: Record<string, string> = {},
) {
  const bundle = await build({
    entryPoints: ["tests/e2e/cloudflare.ts"],
    bundle: true,
    write: false,
    format: "esm",
    platform: "browser",
    target: "es2023",
    conditions: ["workerd", "worker", "browser"],
    external: ["node:*", "cloudflare:*"],
  });
  const script = bundle.outputFiles[0]?.text;
  if (!script) {
    throw new Error("Missing runtime bundle");
  }
  const origin = "https://margaret.test";
  const mf = new Miniflare(
    convertV4MiniflareOptions({
      name: "margaret-test",
      unsafeInspectDurableObjects: true,
      modules: true,
      script,
      compatibilityDate: "2026-10-30",
      compatibilityFlags: ["nodejs_compat"],
      ...(outboundService ? { outboundService } : {}),
      bindings: {
        AUTH_SECRET: "isolated-test-secret-with-over-32-characters",
        WEB_ORIGIN: origin,
        PUBLIC_URL: origin,
        ENABLE_LIVE: "false",
        ...bindings,
      },
      d1Databases: ["AUTH_DB", "DIRECTORY_DB"],
      durableObjects: {
        WORKSPACES: { className: "BusinessWorkspace", useSQLite: true },
      },
    }),
  );
  const auth = await mf.getD1Database("AUTH_DB");
  const directory = await mf.getD1Database("DIRECTORY_DB");
  // D1 exec is line-oriented; prepare complete statements for multiline DDL.
  for (const [db, path] of [
    [auth, "packages/db/schema/auth.sql"],
    [directory, "packages/db/schema/directory.sql"],
  ] as const) {
    const statements = (await readFile(path, "utf8"))
      .split(";")
      .map((s) => s.trim())
      .filter(Boolean);
    await db.batch(statements.map((sql) => db.prepare(sql)));
  }
  let address = 10;
  async function login() {
    const ip = `192.0.2.${address++}`,
      email = crypto.randomUUID() + "@example.test";
    const headers = {
      "content-type": "application/json",
      Origin: origin,
      "CF-Connecting-IP": ip,
    };
    const sent = await mf.dispatchFetch(
      origin + "/auth/email-otp/send-verification-otp",
      {
        method: "POST",
        headers,
        body: JSON.stringify({ email, type: "sign-in" }),
      },
    );
    if (sent.status !== 200) {
      throw new Error("Test OTP request failed: " + (await sent.text()));
    }
    const codeResponse = await mf.dispatchFetch(
      origin + "/test/code?email=" + encodeURIComponent(email),
    );
    const { code } = z
      .object({ code: z.string() })
      .parse(await codeResponse.json());
    const signed = await mf.dispatchFetch(origin + "/auth/sign-in/email-otp", {
      method: "POST",
      headers,
      body: JSON.stringify({ email, otp: code }),
    });
    const account = z
      .object({ token: z.string(), user: z.object({ id: z.string() }) })
      .parse(await signed.json());
    const request = (
      path: string,
      method = "GET",
      body?: unknown,
      businessId?: string,
      extra: Record<string, string> = {},
    ) =>
      mf.dispatchFetch(origin + path, {
        method,
        headers: {
          ...headers,
          Authorization: "Bearer " + account.token,
          "Idempotency-Key": crypto.randomUUID(),
          ...(businessId ? { "X-Business-Id": businessId } : {}),
          ...extra,
        },
        ...(body === undefined ? {} : { body: JSON.stringify(body) }),
      });
    return { ...account, request };
  }
  return { mf, directory, origin, login, close: () => mf.dispose() };
}
