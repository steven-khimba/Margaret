import { Hono } from "hono";
import { bodyLimit } from "hono/body-limit";
import { secureHeaders } from "hono/secure-headers";
import { createAuth } from "./auth";
import { authService } from "./auth-native";
import type { WorkerEnv } from "./worker-env";
import { workspaceGateway } from "./workspace-gateway";

export default {
  async fetch(
    request: Request,
    env: WorkerEnv,
    _ctx: { waitUntil(p: Promise<unknown>): void },
  ) {
    const path = new URL(request.url).pathname;
    if (
      !path.startsWith("/api/") &&
      !path.startsWith("/auth/") &&
      !path.startsWith("/oauth/") &&
      !path.startsWith("/q/") &&
      path !== "/health"
    ) {
      const response = await env.ASSETS.fetch(request).then(
        (asset) => new Response(asset.body, asset),
      );
      response.headers.set("X-Content-Type-Options", "nosniff");
      response.headers.set("Referrer-Policy", "no-referrer");
      response.headers.set("X-Frame-Options", "DENY");
      response.headers.set(
        "Content-Security-Policy",
        "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; connect-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'",
      );
      return response;
    }
    if (
      !env.AUTH_DB ||
      !env.AUTH_SECRET ||
      !env.WEB_ORIGIN ||
      !env.PUBLIC_URL
    ) {
      return Response.json(
        { error: "Sign-in is not configured" },
        { status: 503 },
      );
    }
    const auth = createAuth({
      database: env.AUTH_DB,
      origin: env.WEB_ORIGIN,
      secret: env.AUTH_SECRET,
      env: {
        APPLE_CLIENT_ID: env.APPLE_CLIENT_ID,
        APPLE_CLIENT_SECRET: env.APPLE_CLIENT_SECRET,
        LOGIN_GOOGLE_CLIENT_ID: env.LOGIN_GOOGLE_CLIENT_ID,
        LOGIN_GOOGLE_CLIENT_SECRET: env.LOGIN_GOOGLE_CLIENT_SECRET,
        MICROSOFT_CLIENT_ID: env.MICROSOFT_CLIENT_ID,
        MICROSOFT_CLIENT_SECRET: env.MICROSOFT_CLIENT_SECRET,
      },
      async sendCode(email, code) {
        if (!env.EMAIL || !env.AUTH_EMAIL_FROM) {
          throw new Error("Email delivery is not configured");
        }
        await env.EMAIL.send({
          from: env.AUTH_EMAIL_FROM,
          to: email,
          subject: "Your Margaret sign-in code",
          text: `Your sign-in code is ${code}. It expires in five minutes. If you did not request it, ignore this email.`,
        });
      },
    });
    const authentication = authService(
      auth,
      {
        async query(sql, values) {
          return (
            await env.AUTH_DB.prepare(sql)
              .bind(...values)
              .all()
          ).results;
        },
      },
      env.WEB_ORIGIN,
    );
    if (path.startsWith("/auth/")) {
      const router = new Hono();
      router.use("*", secureHeaders());
      router.use(
        "*",
        bodyLimit({
          maxSize: 16_384,
          onError: () => new Response(null, { status: 413 }),
        }),
      );
      router.all("*", async (c) => {
        const response = await authentication.handler(c.req.raw);
        response.headers.set("Cache-Control", "no-store");
        response.headers.set("Referrer-Policy", "no-referrer");
        return response;
      });
      router.onError(() =>
        Response.json(
          { error: "Sign-in could not be completed" },
          { status: 503, headers: { "Cache-Control": "no-store" } },
        ),
      );
      return router.fetch(request);
    }

    return workspaceGateway(request, env, authentication);
  },
};
