import {
  googleAttemptInput,
  googleConnectInput,
  googlePending,
  googleConfigured,
  googleAuthorization,
  nativeGoogleResult,
  finishGoogle,
} from "./google-oauth";
import { z } from "zod";
import { getCookie, setCookie, deleteCookie } from "hono/cookie";
import {
  mailboxToken,
  assertMailboxCurrent,
  googleJson,
  messageMetadata,
} from "./gmail";
import { type Principal } from "../../../packages/domain/src/index";
import { digest, ProviderUnavailable } from "./providers";
import { type Services, id, fail } from "./context";
export function registerGoogle(services: Services) {
  const { app, config, db, env, scoped, audit, office } = services;
  app.use("/oauth/google/*", async (c, next) => {
    c.header("Cache-Control", "no-store");
    c.header("Referrer-Policy", "no-referrer");
    await next();
  });
  app.get("/api/connections/google", async (c) => {
    const p = c.get("principal");
    if (p.role !== "owner") {
      fail(403, "Only the owner can manage a mailbox");
    }
    const rows = await scoped(
      p,
      async (tx) =>
        (
          await tx.query(
            "SELECT external_id FROM connections WHERE business_id=$1 AND provider='google'",
            [p.businessId],
          )
        ).rows,
    );
    return c.json({
      available: googleConfigured(env),
      connected: rows.length > 0,
      email: rows[0] ? z.string().nullable().parse(rows[0].external_id) : null,
    });
  });
  app.post("/api/connections/:provider/connect", async (c) => {
    const p = c.get("principal");
    if (p.role !== "owner") {
      fail(403, "Only the owner can connect a mailbox");
    }
    if (c.req.param("provider") !== "google") {
      throw new ProviderUnavailable(c.req.param("provider") + " OAuth");
    }
    const body = await c.req.text();
    let payload: unknown = {};
    try {
      if (body) {
        payload = JSON.parse(body);
      }
    } catch {
      fail(400, "Check the submitted connection options");
    }
    const input = googleConnectInput.parse(payload);
    if (!googleConfigured(env)) {
      fail(503, "Gmail connections are not available on this server yet.");
    }
    const state =
      (config.publicTokenScope ? config.publicTokenScope + "." : "") +
      id() +
      id();
    const verifier = id() + id(),
      stateHash = await digest(state);
    await db.query("DELETE FROM oauth_pending WHERE expires_at<now()");
    await scoped(p, async (tx) => {
      await tx.query("SELECT id FROM businesses WHERE id=$1 FOR UPDATE", [
        p.businessId,
      ]);
      await tx.query(
        "INSERT INTO oauth_pending(state_hash,business_id,user_id,verifier,expires_at,client,browser_started) VALUES($1,$2,$3,$4,now()+interval '10 minutes',$5,$6)",
        [
          stateHash,
          p.businessId,
          p.userId,
          verifier,
          input.client,
          input.client === "ios" ? 0 : 1,
        ],
      );
    });
    if (input.client === "ios") {
      const url = new URL(config.publicUrl + "/oauth/google/start");
      url.searchParams.set("state", state);
      return c.json({ url: url.toString(), state });
    }
    setCookie(c, "margaret_oauth_" + stateHash, state, {
      httpOnly: true,
      sameSite: "Lax",
      secure: !config.local,
      path: "/oauth/google",
      maxAge: 600,
    });
    return c.json({ url: await googleAuthorization(config, state, verifier) });
  });
  // The system browser has its own cookie jar. Consume a one-use launch link there
  // before setting its state cookie; no app session or Google token travels in a URL.
  app.get("/oauth/google/start", async (c) => {
    const { state } = googleAttemptInput.parse({ state: c.req.query("state") });
    const stateHash = await digest(state);
    const found = (
      await db.query(
        "SELECT * FROM oauth_pending WHERE state_hash=$1 AND expires_at>now() AND client='ios' AND browser_started=0",
        [stateHash],
      )
    ).rows[0];
    if (!found) {
      fail(
        400,
        "This connection link expired or was already opened. Start again from Settings.",
      );
    }
    const pending = googlePending.parse(found);
    const p: Principal = {
      businessId: pending.business_id,
      userId: pending.user_id,
      role: "owner",
    };
    await scoped(p, async (tx) => {
      await tx.query("SELECT id FROM businesses WHERE id=$1 FOR UPDATE", [
        p.businessId,
      ]);
      const owner = (
        await tx.query(
          "SELECT 1 FROM memberships WHERE business_id=$1 AND user_id=$2 AND role='owner'",
          [p.businessId, p.userId],
        )
      ).rows.length;
      if (!owner) {
        fail(403, "Business owner access has changed");
      }
      const changed = (
        await tx.query(
          "UPDATE oauth_pending SET browser_started=1 WHERE state_hash=$1 AND expires_at>now() AND client='ios' AND browser_started=0 RETURNING state_hash",
          [stateHash],
        )
      ).rows.length;
      if (!changed) {
        fail(
          400,
          "This connection link expired or was already opened. Start again from Settings.",
        );
      }
    });
    setCookie(c, "margaret_oauth_" + stateHash, state, {
      httpOnly: true,
      sameSite: "Lax",
      secure: !config.local,
      path: "/oauth/google",
      maxAge: 600,
    });
    return c.redirect(
      await googleAuthorization(config, state, pending.verifier),
    );
  });
  app.delete("/api/connections/google/attempt", async (c) => {
    const p = c.get("principal");
    if (p.role !== "owner") {
      fail(403, "Only the owner can manage a mailbox");
    }
    const { state } = googleAttemptInput.parse(await c.req.json());
    await scoped(p, async (tx) => {
      await tx.query("SELECT id FROM businesses WHERE id=$1 FOR UPDATE", [
        p.businessId,
      ]);
      await tx.query(
        "DELETE FROM oauth_pending WHERE state_hash=$1 AND business_id=$2 AND user_id=$3 AND client='ios'",
        [await digest(state), p.businessId, p.userId],
      );
    });
    return c.json({ ok: true });
  });
  app.get("/oauth/google/callback", async (c) => {
    const state = c.req.query("state"),
      code = c.req.query("code");
    if (!state || state.length > 160) {
      fail(
        400,
        "Google connection state did not match. Start again from Settings.",
      );
    }
    const stateHash = await digest(state),
      cookieName = "margaret_oauth_" + stateHash;
    if (state !== getCookie(c, cookieName)) {
      fail(
        400,
        "Google connection state did not match. Start again from Settings.",
      );
    }
    deleteCookie(c, cookieName, { path: "/oauth/google" });
    const found = (
      await db.query(
        "SELECT * FROM oauth_pending WHERE state_hash=$1 AND expires_at>now() AND browser_started=1",
        [stateHash],
      )
    ).rows[0];
    if (!found) {
      fail(
        400,
        "Google connection expired or was declined. Start again from Settings.",
      );
    }
    const pending = googlePending.parse(found);
    try {
      if (!code) {
        fail(
          400,
          "Google connection expired or was declined. Start again from Settings.",
        );
      }
      await finishGoogle(services, pending, stateHash, code);
    } catch (error) {
      if (pending.client !== "ios") {
        throw error;
      }
      await db.query("DELETE FROM oauth_pending WHERE state_hash=$1", [
        stateHash,
      ]);
      return c.redirect(
        nativeGoogleResult(
          state,
          c.req.query("error") === "access_denied" ? "cancelled" : "failed",
        ),
      );
    }
    return c.redirect(
      pending.client === "ios"
        ? nativeGoogleResult(state, "connected")
        : (env.WEB_ORIGIN || "http://127.0.0.1:5188") + "/?google=connected",
    );
  });
  app.get("/api/gmail/messages", async (c) => {
    const p = c.get("principal");
    office(p);
    const access = await scoped(p, (tx) => mailboxToken(tx, p.businessId, env));
    const list = z
      .object({ messages: z.array(z.object({ id: z.string() })).optional() })
      .parse(
        await googleJson(
          "https://gmail.googleapis.com/gmail/v1/users/me/messages?maxResults=10&q=" +
            encodeURIComponent(
              "in:inbox newer_than:30d -category:promotions -category:social",
            ),
          access.token,
        ),
      );
    await scoped(p, (tx) =>
      assertMailboxCurrent(tx, p.businessId, access.generation),
    );
    const messages = await Promise.all(
      (list.messages || []).map((m) => messageMetadata(access.token, m.id)),
    );
    return c.json(
      await scoped(p, async (tx) => {
        await assertMailboxCurrent(tx, p.businessId, access.generation);
        return { messages };
      }),
    );
  });
  app.post("/api/gmail/messages/:id/import", async (c) => {
    const p = c.get("principal");
    office(p);
    const access = await scoped(p, (tx) => mailboxToken(tx, p.businessId, env));
    const message = await messageMetadata(access.token, c.req.param("id"));
    return c.json(
      await scoped(p, async (tx) => {
        await assertMailboxCurrent(tx, p.businessId, access.generation);
        const existing = (
          await tx.query(
            "SELECT * FROM jobs WHERE business_id=$1 AND source_message_id=$2",
            [p.businessId, message.id],
          )
        ).rows[0];
        if (existing) {
          return existing;
        }
        const email =
          message.from.match(/<([^<>\s]+@[^<>\s]+)>/)?.[1] ||
          (message.from.match(/^[^\s<>]+@[^\s<>]+$/) ? message.from : "");
        const customer =
          message.from
            .replace(/<[^>]*>/g, "")
            .replaceAll('"', "")
            .trim()
            .slice(0, 160) ||
          email ||
          "Email customer";
        const title = (message.subject || "Email enquiry").slice(0, 200);
        const jobId = id();
        const result = (
          await tx.query(
            "INSERT INTO jobs(id,business_id,customer,email,title,trade,source_message_id) VALUES($1,$2,$3,$4,$5,'unspecified',$6) RETURNING *",
            [jobId, p.businessId, customer, email, title, message.id],
          )
        ).rows[0];
        await tx.query(
          "INSERT INTO notes(id,business_id,job_id,author_id,body) VALUES($1,$2,$3,$4,$5)",
          [
            id(),
            p.businessId,
            jobId,
            p.userId,
            "Imported Gmail summary (untrusted customer content): " +
              message.snippet.slice(0, 4000),
          ],
        );
        await audit(tx, p, "gmail.enquiry_imported", jobId);
        return result;
      }),
      201,
    );
  });
  app.delete("/api/connections/google", async (c) => {
    const p = c.get("principal");
    if (p.role !== "owner") {
      fail(403, "Only the owner can disconnect a mailbox");
    }
    await scoped(p, async (tx) => {
      await tx.query("SELECT id FROM businesses WHERE id=$1 FOR UPDATE", [
        p.businessId,
      ]);
      await tx.query("DELETE FROM oauth_pending WHERE business_id=$1", [
        p.businessId,
      ]);
      await tx.query(
        "DELETE FROM connections WHERE business_id=$1 AND provider='google'",
        [p.businessId],
      );
      await audit(tx, p, "google.disconnected", "google");
    });
    return c.json({
      ok: true,
      note: "Stored access removed. Google account access can also be revoked in Google Account settings.",
    });
  });
}
