import { z } from "zod";
import { required } from "../../../packages/domain/src/required";
import { getCookie, setCookie, deleteCookie } from "hono/cookie";
import {
  mailboxToken,
  assertMailboxCurrent,
  googleJson,
  messageMetadata,
} from "./gmail";
import { encrypt } from "./providers";
import { type Principal } from "../../../packages/domain/src/index";
import { digest, ProviderUnavailable } from "./providers";
import { type Services, id, fail } from "./context";
export function registerGoogle(services: Services) {
  const { app, config, db, env, scoped, audit, office } = services;
  app.post("/api/connections/:provider/connect", async (c) => {
    const p = c.get("principal");
    if (p.role !== "owner") {
      fail(403, "Only the owner can connect a mailbox");
    }
    if (c.req.param("provider") !== "google") {
      throw new ProviderUnavailable(c.req.param("provider") + " OAuth");
    }
    if (!env.GOOGLE_CLIENT_ID || !env.GOOGLE_CLIENT_SECRET || !env.TOKEN_KEY) {
      fail(
        503,
        "Set GOOGLE_CLIENT_ID and GOOGLE_CLIENT_SECRET in the local .env file. See docs/google-setup.md.",
      );
    }
    const state =
        (config.publicTokenScope ? config.publicTokenScope + "." : "") +
        id() +
        id(),
      verifier = id() + id(),
      stateHash = await digest(state);
    await db.query("DELETE FROM oauth_pending WHERE expires_at<now()");
    await scoped(p, async (tx) => {
      await tx.query("SELECT id FROM businesses WHERE id=$1 FOR UPDATE", [
        p.businessId,
      ]);
      await tx.query(
        "INSERT INTO oauth_pending(state_hash,business_id,user_id,verifier,expires_at) VALUES($1,$2,$3,$4,now()+interval '10 minutes')",
        [stateHash, p.businessId, p.userId, verifier],
      );
    });
    setCookie(c, "margaret_oauth_" + stateHash, state, {
      httpOnly: true,
      sameSite: "Lax",
      secure: !config.local,
      path: "/oauth/google",
      maxAge: 600,
    });
    const challenge = btoa(
      String.fromCharCode(
        ...new Uint8Array(
          await crypto.subtle.digest(
            "SHA-256",
            new TextEncoder().encode(verifier),
          ),
        ),
      ),
    )
      .replaceAll("+", "-")
      .replaceAll("/", "_")
      .replaceAll("=", "");
    const url = new URL("https://accounts.google.com/o/oauth2/v2/auth");
    url.search = new URLSearchParams({
      client_id: required(env.GOOGLE_CLIENT_ID),
      redirect_uri: config.publicUrl + "/oauth/google/callback",
      response_type: "code",
      scope: "https://www.googleapis.com/auth/gmail.readonly",
      access_type: "offline",
      prompt: "consent",
      state,
      code_challenge: challenge,
      code_challenge_method: "S256",
      ...(env.GOOGLE_TEST_MAILBOX
        ? { login_hint: env.GOOGLE_TEST_MAILBOX }
        : {}),
    }).toString();
    return c.json({ url: url.toString() });
  });
  app.get("/oauth/google/callback", async (c) => {
    const state = c.req.query("state"),
      code = c.req.query("code");
    if (!state) {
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
    const pending = (
      await db.query(
        "SELECT * FROM oauth_pending WHERE state_hash=$1 AND expires_at>now()",
        [stateHash],
      )
    ).rows[0];
    if (!pending || !code) {
      fail(
        400,
        "Google connection expired or was declined. Start again from Settings.",
      );
    }
    if (!env.GOOGLE_CLIENT_ID || !env.GOOGLE_CLIENT_SECRET || !env.TOKEN_KEY) {
      fail(503, "Google OAuth is not configured");
    }
    const member = (
      await db.query(
        "SELECT 1 FROM memberships WHERE business_id=$1 AND user_id=$2 AND role='owner'",
        [pending.business_id, pending.user_id],
      )
    ).rows.length;
    if (!member) {
      fail(403, "Business owner access has changed");
    }
    const r = await fetch("https://oauth2.googleapis.com/token", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      signal: AbortSignal.timeout(15000),
      body: new URLSearchParams({
        code: required(code),
        client_id: required(env.GOOGLE_CLIENT_ID),
        client_secret: required(env.GOOGLE_CLIENT_SECRET),
        redirect_uri: config.publicUrl + "/oauth/google/callback",
        grant_type: "authorization_code",
        code_verifier: z.string().parse(pending.verifier),
      }),
    });
    if (!r.ok) {
      fail(
        503,
        "Google could not finish the connection. Start again from Settings.",
      );
    }
    const invalidProviderResponse = () =>
      fail(
        503,
        "Google returned an invalid connection response. Start again from Settings.",
      );
    const tokenBody: unknown = await r.json().catch(invalidProviderResponse);
    const grant = z
      .object({
        access_token: z.string().optional(),
        refresh_token: z.string().optional(),
        scope: z.string().optional(),
        expires_in: z.number().positive().optional(),
      })
      .safeParse(tokenBody);
    const tokens = grant.success ? grant.data : invalidProviderResponse();
    if (
      !tokens.access_token ||
      !tokens.refresh_token ||
      !String(tokens.scope || "")
        .split(" ")
        .includes("https://www.googleapis.com/auth/gmail.readonly")
    ) {
      fail(
        400,
        "Gmail read access was not granted. Reconnect and approve the requested access.",
      );
    }
    const profile = z
      .object({ emailAddress: z.string() })
      .parse(
        await googleJson(
          "https://gmail.googleapis.com/gmail/v1/users/me/profile",
          tokens.access_token,
        ),
      );
    if (
      env.GOOGLE_TEST_MAILBOX &&
      profile.emailAddress.toLowerCase() !==
        env.GOOGLE_TEST_MAILBOX.toLowerCase()
    ) {
      fail(403, "Choose the configured test mailbox.");
    }
    const p: Principal = {
      businessId: z.string().parse(pending.business_id),
      userId: z.string().parse(pending.user_id),
      role: "owner",
    };
    await scoped(p, async (tx) => {
      await tx.query("SELECT id FROM businesses WHERE id=$1 FOR UPDATE", [
        p.businessId,
      ]);
      const currentOwner = (
        await tx.query(
          "SELECT 1 FROM memberships WHERE business_id=$1 AND user_id=$2 AND role='owner'",
          [p.businessId, p.userId],
        )
      ).rows.length;
      if (!currentOwner) {
        fail(403, "Business owner access has changed");
      }
      const valid = (
        await tx.query(
          "DELETE FROM oauth_pending WHERE state_hash=$1 AND business_id=$2 AND user_id=$3 AND expires_at>now() RETURNING state_hash",
          [stateHash, p.businessId, p.userId],
        )
      ).rows.length;
      if (!valid) {
        fail(
          400,
          "Google connection expired or was cancelled. Start again from Settings.",
        );
      }
      await tx.query(
        "INSERT INTO connections(business_id,provider,encrypted_tokens,external_id) VALUES($1,'google',$2,$3) ON CONFLICT(business_id,provider) DO UPDATE SET encrypted_tokens=excluded.encrypted_tokens,external_id=excluded.external_id,generation=excluded.generation,updated_at=now()",
        [
          p.businessId,
          await encrypt(
            {
              ...tokens,
              expires_at: Date.now() + Number(tokens.expires_in || 3600) * 1000,
            },
            required(env.TOKEN_KEY),
          ),
          profile.emailAddress,
        ],
      );
      await audit(tx, p, "google.connected", "google");
    });
    return c.redirect(
      (env.WEB_ORIGIN || "http://127.0.0.1:5188") + "/?google=connected",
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
