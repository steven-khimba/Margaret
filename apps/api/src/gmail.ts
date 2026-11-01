import type { Database } from "../../../packages/db/src/index";
import { z } from "zod";
import { fail } from "./context";
import { decrypt, encrypt, ProviderUnavailable } from "./providers";
export interface GoogleTokens {
  access_token: string;
  refresh_token: string;
  expires_at: number;
  scope: string;
}
export async function googleJson(url: string, token: string) {
  const r = await fetch(url, {
    headers: { Authorization: "Bearer " + token },
    signal: AbortSignal.timeout(15000),
  });
  if (!r.ok) {
    throw new Error(
      `Google request failed (${r.status}); reconnect if access was revoked`,
    );
  }
  return r.json();
}
export async function mailboxToken(
  tx: Database,
  businessId: string,
  env: Record<string, string | undefined>,
) {
  if (!env.TOKEN_KEY) {
    throw new ProviderUnavailable("Credential encryption");
  }
  const connection = (
    await tx.query(
      "SELECT encrypted_tokens,generation FROM connections WHERE business_id=$1 AND provider='google' FOR UPDATE",
      [businessId],
    )
  ).rows[0];
  if (!connection) {
    throw new ProviderUnavailable("Gmail");
  }
  const generation = z.string().uuid().parse(connection.generation);
  const tokens = await decrypt<GoogleTokens>(
    connection.encrypted_tokens,
    env.TOKEN_KEY,
  );
  if (tokens.expires_at > Date.now() + 60000) {
    return { token: tokens.access_token, generation };
  }
  if (!env.GOOGLE_CLIENT_ID || !env.GOOGLE_CLIENT_SECRET) {
    throw new ProviderUnavailable("Google OAuth");
  }
  const r = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      client_id: env.GOOGLE_CLIENT_ID,
      client_secret: env.GOOGLE_CLIENT_SECRET,
      grant_type: "refresh_token",
      refresh_token: tokens.refresh_token,
    }),
    signal: AbortSignal.timeout(15000),
  });
  if (!r.ok) {
    throw new ProviderUnavailable("Gmail access; reconnect your mailbox");
  }
  const next: any = await r.json();
  if (!next.access_token) {
    throw new ProviderUnavailable("Gmail access");
  }
  tokens.access_token = next.access_token;
  tokens.refresh_token = next.refresh_token || tokens.refresh_token;
  tokens.expires_at = Date.now() + Number(next.expires_in || 3600) * 1000;
  await tx.query(
    "UPDATE connections SET encrypted_tokens=$1,updated_at=now() WHERE business_id=$2 AND provider='google'",
    [await encrypt(tokens, env.TOKEN_KEY), businessId],
  );
  return { token: tokens.access_token, generation };
}
// Connect, disconnect and result validation share the business lock. Network
// requests may finish after disconnect, but their results cannot be released.
export async function assertMailboxCurrent(
  tx: Database,
  businessId: string,
  generation: string,
) {
  await tx.query("SELECT id FROM businesses WHERE id=$1 FOR UPDATE", [
    businessId,
  ]);
  const { rows } = await tx.query(
    "SELECT generation FROM connections WHERE business_id=$1 AND provider='google'",
    [businessId],
  );
  if (!rows[0] || z.string().uuid().parse(rows[0].generation) !== generation) {
    fail(
      409,
      "Gmail access changed. Check the current connection and try again.",
    );
  }
}
export async function messageMetadata(token: string, messageId: string) {
  if (!/^[a-zA-Z0-9_-]{1,100}$/.test(messageId)) {
    throw new Error("Invalid message ID");
  }
  const msg = await googleJson(
    "https://gmail.googleapis.com/gmail/v1/users/me/messages/" +
      messageId +
      "?format=metadata&metadataHeaders=From&metadataHeaders=Subject&metadataHeaders=Date",
    token,
  );
  const header = (name: string) =>
    String(
      msg.payload?.headers?.find(
        (h: any) => h.name.toLowerCase() === name.toLowerCase(),
      )?.value || "",
    );
  return {
    id: msg.id,
    threadId: msg.threadId,
    from: header("From"),
    subject: header("Subject"),
    date: header("Date"),
    snippet: String(msg.snippet || ""),
  };
}
