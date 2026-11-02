import { z } from "zod";
import { required } from "../../../packages/domain/src/required";
import type { Principal } from "../../../packages/domain/src/index";
import { googleJson } from "./gmail";
import { encrypt } from "./providers";
import { fail, type Config, type Services } from "./context";

export const googleConnectInput = z
  .object({ client: z.enum(["web", "ios"]).default("web") })
  .strict();
export const googleAttemptInput = z
  .object({ state: z.string().min(40).max(160) })
  .strict();
export const googlePending = z.object({
  business_id: z.string(),
  user_id: z.string(),
  verifier: z.string(),
  client: z.enum(["web", "ios"]),
  browser_started: z.number().int().min(0).max(1),
});
export function googleConfigured(env: Config["env"]) {
  return !!(env.GOOGLE_CLIENT_ID && env.GOOGLE_CLIENT_SECRET && env.TOKEN_KEY);
}
export async function googleAuthorization(
  config: Config,
  state: string,
  verifier: string,
) {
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
    client_id: required(config.env.GOOGLE_CLIENT_ID),
    redirect_uri: config.publicUrl + "/oauth/google/callback",
    response_type: "code",
    scope: "https://www.googleapis.com/auth/gmail.readonly",
    access_type: "offline",
    prompt: "consent",
    state,
    code_challenge: challenge,
    code_challenge_method: "S256",
    ...(config.env.GOOGLE_TEST_MAILBOX
      ? { login_hint: config.env.GOOGLE_TEST_MAILBOX }
      : {}),
  }).toString();
  return url.toString();
}
export function nativeGoogleResult(
  state: string,
  result: "connected" | "cancelled" | "failed",
) {
  const url = new URL("ie.margaret.app://gmail");
  url.search = new URLSearchParams({ state, result }).toString();
  return url.toString();
}
export async function finishGoogle(
  services: Services,
  pending: z.infer<typeof googlePending>,
  stateHash: string,
  code: string,
) {
  const { env, db, config, scoped, audit } = services;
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
      code,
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
    profile.emailAddress.toLowerCase() !== env.GOOGLE_TEST_MAILBOX.toLowerCase()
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
}
