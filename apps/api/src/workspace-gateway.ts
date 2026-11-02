import { applicationBodyLimit } from "./http-limits";
import { Hono } from "hono";
import { HTTPException } from "hono/http-exception";
import { secureHeaders } from "hono/secure-headers";
import { z, ZodError } from "zod";
import type { WorkerEnv } from "./worker-env";
import type { authService } from "./auth-native";
import { fail } from "./context";
import {
  createBusiness,
  findMembership,
  listBusinesses,
} from "./workspace-directory";

export function workspaceGateway(
  request: Request,
  env: WorkerEnv,
  auth: ReturnType<typeof authService>,
) {
  const app = new Hono();
  app.use("*", secureHeaders());
  app.use("*", applicationBodyLimit);
  app.onError((error, c) => {
    if (error instanceof HTTPException) {
      return c.json({ error: error.message }, error.status);
    }
    if (error instanceof ZodError) {
      return c.json({ error: "Check the submitted fields" }, 400);
    }
    console.error("workspace_request_failed", error.name);
    return c.json({ error: "The request could not be completed" }, 500);
  });
  app.all("*", async (c) => {
    const url = new URL(c.req.url);
    if (
      ["/oauth/google/callback", "/oauth/google/start"].includes(
        url.pathname,
      ) &&
      !z.uuid().safeParse(url.searchParams.get("state")?.split(".")[0]).success
    ) {
      fail(
        400,
        "Google connection state did not match. Start again from Settings.",
      );
    }
    if (!env.DIRECTORY_DB || !env.WORKSPACES) {
      fail(503, "The workspace is not configured");
    }
    if (url.pathname === "/health") {
      return c.json({ ok: true, mode: "production" });
    }
    const headers = new Headers(c.req.raw.headers);
    headers.delete("X-Margaret-Workspace");
    headers.delete("X-Margaret-Public-Workspace");
    const sessionHeaders = new Headers();
    let businessId: string;
    if (url.pathname.startsWith("/api/")) {
      c.header("Cache-Control", "no-store");
      const origin = c.req.header("Origin");
      if (origin && origin !== env.WEB_ORIGIN) {
        fail(403, "This browser origin is not allowed");
      }
      const user = await auth.authenticate(c.req.raw, sessionHeaders);
      for (const cookie of sessionHeaders.getSetCookie()) {
        c.header("Set-Cookie", cookie, { append: true });
      }
      if (!user) {
        fail(401, "Sign in to continue");
      }
      if (
        !["GET", "HEAD", "OPTIONS"].includes(c.req.method) &&
        !c.req.header("Authorization") &&
        !origin
      ) {
        fail(403, "A browser origin is required");
      }
      if (url.pathname === "/api/businesses") {
        if (c.req.method === "GET") {
          return c.json(await listBusinesses(env.DIRECTORY_DB, user));
        }
        if (c.req.method === "POST") {
          return c.json(
            await createBusiness(env.DIRECTORY_DB, user, await c.req.json()),
            201,
          );
        }
        return c.json({ error: "Method not allowed" }, 405);
      }
      const identity = await findMembership(
        env.DIRECTORY_DB,
        user,
        c.req.header("X-Business-Id") || "",
      );
      businessId = identity.business.id;
      headers.set("X-Margaret-Workspace", JSON.stringify(identity));
    } else {
      const token = url.pathname.startsWith("/q/")
        ? url.pathname.slice(3)
        : ["/oauth/google/callback", "/oauth/google/start"].includes(
              url.pathname,
            )
          ? url.searchParams.get("state")
          : null;
      const scope = z.uuid().safeParse(token?.split(".")[0]);
      if (!scope.success) {
        fail(404, "This link is unavailable");
      }
      businessId = scope.data;
      headers.set("X-Margaret-Public-Workspace", businessId);
    }
    const namespace = env.WORKSPACES.jurisdiction("eu");
    const response = await namespace
      .get(namespace.idFromName(businessId))
      .fetch(c.req.url, {
        method: c.req.method,
        redirect: "manual",
        headers: Object.fromEntries(headers),
        ...(["GET", "HEAD"].includes(c.req.method)
          ? {}
          : { body: await c.req.arrayBuffer() }),
      });
    return new Response(await response.arrayBuffer(), {
      status: response.status,
      headers: new Headers(Array.from(response.headers.entries())),
    });
  });
  return app.fetch(request);
}
