import { registerCallAttachments } from "./routes-call-attachments";
import { registerNotes } from "./routes-notes";
import { registerDocuments } from "./routes-documents";
import { registerDocumentSettings } from "./routes-document-settings";
import { registerDocumentAssets } from "./routes-document-assets";
import { applicationBodyLimit } from "./http-limits";
import { registerWeather } from "./routes-weather";
import { registerSchedule } from "./routes-schedule";
import { registerAddresses } from "./routes-addresses";
import { registerLearning } from "./routes-learning";
import { registerCustomers } from "./routes-customers";
import { registerHistory } from "./routes-history";
import { registerDrafts } from "./routes-drafts";
import { required } from "../../../packages/domain/src/required";
import { Hono } from "hono";
import { cors } from "hono/cors";
import { secureHeaders } from "hono/secure-headers";
import { HTTPException } from "hono/http-exception";
import { z, ZodError } from "zod";
import { type Principal } from "../../../packages/domain/src/index";
import { ProviderUnavailable } from "./providers";
import { createServices, type Config, fail, id } from "./context";
import { registerJobs } from "./routes-jobs";
import { registerQuotes } from "./routes-quotes";
import { registerRecords } from "./routes-records";
import { registerAssistant } from "./routes-assistant";
import { registerGoogle } from "./routes-google";
import { registerVoice } from "./routes-voice";
export function createApp(config: Config) {
  const app = new Hono<{ Variables: { principal: Principal } }>();
  const { db, env } = config;
  app.use("*", secureHeaders());
  app.use("*", applicationBodyLimit);
  app.use("/api/*", async (c, next) => {
    const origin = c.req.header("Origin");
    const allowed = config.local
      ? ["http://127.0.0.1:5188", "http://127.0.0.1:5190", env.WEB_ORIGIN]
      : [env.WEB_ORIGIN];
    if (origin && !allowed.includes(origin)) {
      fail(403, "This browser origin is not allowed");
    }
    return await next();
  });
  app.use(
    "/api/*",
    cors({
      origin: env.WEB_ORIGIN || "http://127.0.0.1:5188",
      allowHeaders: [
        "Content-Type",
        "Authorization",
        "X-Business-Id",
        "Idempotency-Key",
      ],
    }),
  );
  app.onError((e, c) => {
    if (e instanceof HTTPException) {
      return c.json({ error: e.message }, e.status);
    }
    if (e instanceof ZodError) {
      return c.json(
        { error: "Check the submitted fields", issues: e.issues },
        400,
      );
    }
    if (e instanceof ProviderUnavailable) {
      return c.json({ error: e.message }, 503);
    }
    console.error("request_failed", e.name);
    return c.json({ error: "The request could not be completed" }, 500);
  });
  app.get("/health", (c) =>
    c.json({ ok: true, mode: config.local ? "local" : "production" }),
  );
  app.all("/auth/*", async (c) => {
    if (!config.authHandler) {
      fail(503, "Authentication is not configured");
    }
    return config.authHandler(c.req.raw);
  });
  app.use("/api/*", async (c, next) => {
    if (!config.authenticate) {
      fail(503, "Authentication is not configured");
    }
    const sessionHeaders = new Headers();
    const userId = await config.authenticate(c.req.raw, sessionHeaders);
    for (const cookie of sessionHeaders.getSetCookie()) {
      c.header("Set-Cookie", cookie, { append: true });
    }
    c.header("Cache-Control", "no-store");
    if (!userId) {
      fail(401, "Sign in to continue");
    }
    if (
      !["GET", "HEAD", "OPTIONS"].includes(c.req.method) &&
      !c.req.header("Authorization") &&
      !c.req.header("Origin")
    ) {
      fail(403, "A browser origin is required");
    }
    if (config.principal) {
      if (config.principal.userId !== userId) {
        fail(403, "Workspace identity mismatch");
      }
      c.set("principal", config.principal);
      return await next();
    }
    if (c.req.path === "/api/businesses" && c.req.method === "GET") {
      return c.json(
        (
          await db.query(
            "SELECT b.id,b.name,b.country,b.currency,m.role FROM businesses b JOIN memberships m ON m.business_id=b.id WHERE m.user_id=$1",
            [userId],
          )
        ).rows,
      );
    }
    if (c.req.path === "/api/businesses" && c.req.method === "POST") {
      const input = z
        .object({
          name: z.string().trim().min(1).max(160),
          country: z.enum(["IE", "GB"]),
        })
        .parse(await c.req.json());
      return c.json(
        await db.transaction(async (tx) => {
          await tx.query("SELECT pg_advisory_xact_lock(hashtext($1))", [
            userId,
          ]);
          if (
            (
              await tx.query(
                "SELECT 1 FROM memberships WHERE user_id=$1 AND role='owner'",
                [userId],
              )
            ).rows.length
          ) {
            fail(409, "You already own a business");
          }
          const bid = id();
          await tx.query(
            "INSERT INTO businesses(id,name,country,currency) VALUES($1,$2,$3,$4)",
            [
              bid,
              input.name,
              input.country,
              input.country === "IE" ? "EUR" : "GBP",
            ],
          );
          await tx.query("INSERT INTO memberships VALUES($1,$2,'owner')", [
            bid,
            userId,
          ]);
          return { id: bid };
        }),
        201,
      );
    }
    const businessId =
      c.req.header("X-Business-Id") || (config.local ? "local-business" : "");
    const { rows } = await db.query(
      "SELECT role FROM memberships WHERE business_id=$1 AND user_id=$2",
      [businessId, userId],
    );
    if (!rows.length) {
      fail(403, "You do not have access to this business");
    }
    c.set("principal", {
      userId,
      businessId,
      role: z.enum(["owner", "admin", "crew"]).parse(required(rows[0]).role),
    });
    return await next();
  });
  const services = createServices(app, config);
  registerJobs(services);
  registerNotes(services);
  registerCallAttachments(services);
  registerQuotes(services);
  registerRecords(services);
  registerLearning(services);
  registerCustomers(services);
  registerHistory(services);
  registerDrafts(services);
  registerAssistant(services);
  registerGoogle(services);
  registerVoice(services);
  registerAddresses(services);
  registerSchedule(services);
  registerWeather(services);
  registerDocuments(services);
  registerDocumentSettings(services);
  registerDocumentAssets(services);
  return app;
}
