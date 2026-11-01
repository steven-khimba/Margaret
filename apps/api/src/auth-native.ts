import { z } from "zod";
import type { MargaretAuth } from "./auth";

export interface AuthSQL {
  query(sql: string, values: (string | number)[]): Promise<unknown[]>;
}
export const nativeSchema = `CREATE TABLE IF NOT EXISTS native_grant (
  code_hash TEXT PRIMARY KEY, challenge TEXT NOT NULL, token TEXT NOT NULL, expires_at INTEGER NOT NULL
)`;
const handoff = z.object({
  state: z.string().regex(/^[A-Za-z0-9_-]{32,128}$/),
  challenge: z.string().regex(/^[A-Za-z0-9_-]{43}$/),
});
const exchange = z.object({
  code: z.string().uuid(),
  verifier: z.string().regex(/^[A-Za-z0-9_-]{43,128}$/),
});
async function hash(value: string) {
  const bytes = new Uint8Array(
    await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value)),
  );
  return btoa(String.fromCharCode(...bytes))
    .replaceAll("+", "-")
    .replaceAll("/", "_")
    .replaceAll("=", "");
}
export function authService(auth: MargaretAuth, sql: AuthSQL, origin: string) {
  return {
    async authenticate(request: Request, responseHeaders?: Headers) {
      const { response: session, headers } = await auth.api.getSession({
        headers: request.headers,
        returnHeaders: true,
      });
      for (const cookie of headers.getSetCookie()) {
        responseHeaders?.append("Set-Cookie", cookie);
      }
      return session?.user.id ?? null;
    },
    async handler(request: Request): Promise<Response> {
      const path = new URL(request.url).pathname;
      const requestOrigin = request.headers.get("Origin");
      if (
        request.method === "POST" &&
        requestOrigin &&
        requestOrigin !== origin &&
        !(
          path === "/auth/callback/apple" &&
          requestOrigin === "https://appleid.apple.com"
        )
      ) {
        return new Response(null, { status: 403 });
      }
      if (path === "/auth/native/start" && request.method === "GET") {
        const params = new URL(request.url).searchParams;
        const input = handoff
          .extend({ provider: z.enum(["apple", "google", "microsoft"]) })
          .safeParse(Object.fromEntries(params));
        if (!input.success) {
          return new Response(null, { status: 400 });
        }
        const callback = new URL(origin);
        callback.searchParams.set("native", "1");
        callback.searchParams.set("state", input.data.state);
        callback.searchParams.set("challenge", input.data.challenge);
        const response = await auth.handler(
          new Request(origin + "/auth/sign-in/social", {
            method: "POST",
            headers: {
              Origin: origin,
              "Content-Type": "application/json",
              "cf-connecting-ip":
                request.headers.get("cf-connecting-ip") || "127.0.0.1",
            },
            body: JSON.stringify({
              provider: input.data.provider,
              callbackURL: callback.href,
              errorCallbackURL: callback.href + "&signin=failed",
            }),
          }),
        );
        if (!response.ok) {
          return response;
        }
        const result = z
          .object({ url: z.string().url() })
          .parse(await response.json());
        const headers = new Headers(response.headers);
        headers.set("Location", result.url);
        headers.set("Cache-Control", "no-store");
        return new Response(null, { status: 302, headers });
      }
      if (path === "/auth/session" && request.method === "GET") {
        const { response: session, headers } = await auth.api.getSession({
          headers: request.headers,
          returnHeaders: true,
        });
        headers.set("Cache-Control", "no-store");
        return Response.json(
          session
            ? { user: { id: session.user.id, email: session.user.email } }
            : null,
          { headers },
        );
      }
      if (path === "/auth/native/complete" && request.method === "POST") {
        if (request.headers.get("Origin") !== origin) {
          return new Response(null, { status: 403 });
        }
        const input = handoff.safeParse(await request.json());
        if (!input.success) {
          return new Response(null, { status: 400 });
        }
        const session = await auth.api.getSession({
          headers: request.headers,
          query: { disableRefresh: true },
        });
        if (!session) {
          return new Response(null, { status: 401 });
        }
        const code = crypto.randomUUID();
        await sql.query("DELETE FROM native_grant WHERE expires_at < ?", [
          Date.now(),
        ]);
        await sql.query(
          "INSERT INTO native_grant(code_hash,challenge,token,expires_at) VALUES(?,?,?,?)",
          [
            await hash(code),
            input.data.challenge,
            session.session.token,
            Date.now() + 60_000,
          ],
        );
        const url = new URL("ie.margaret.app://auth");
        url.searchParams.set("code", code);
        url.searchParams.set("state", input.data.state);
        return Response.json(
          { url: url.href },
          { headers: { "Cache-Control": "no-store" } },
        );
      }
      if (path === "/auth/native/exchange" && request.method === "POST") {
        const input = exchange.safeParse(await request.json());
        if (!input.success) {
          return new Response(null, { status: 400 });
        }
        // Atomic consume, bound to the native client's PKCE verifier; an intercepted code is useless.
        const rows = await sql.query(
          "DELETE FROM native_grant WHERE code_hash=? AND challenge=? AND expires_at>=? RETURNING token",
          [
            await hash(input.data.code),
            await hash(input.data.verifier),
            Date.now(),
          ],
        );
        const result = z.object({ token: z.string() }).safeParse(rows[0]);
        if (!result.success) {
          return new Response(null, { status: 401 });
        }
        const session = await auth.api.getSession({
          query: { disableRefresh: true },
          headers: new Headers({
            Authorization: `Bearer ${result.data.token}`,
          }),
        });
        if (!session) {
          return new Response(null, { status: 401 });
        }
        return Response.json(result.data, {
          headers: { "Cache-Control": "no-store" },
        });
      }
      return auth.handler(request);
    },
  };
}
