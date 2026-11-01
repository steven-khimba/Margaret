import type { Database } from "../../../packages/db/src/index";
import { z } from "zod";
import { fail } from "./context";
import { decrypt, encrypt, ProviderUnavailable } from "./providers";
// Generations are opaque consent identifiers. SQLite and existing PostgreSQL
// connections use different encodings; preserve both without rewriting stored data.
const connectionGeneration = z.union([
  z.uuid(),
  z.string().regex(/^[0-9a-f]{32}$/),
]);
export const googleTokens = z.object({
  access_token: z.string().min(1),
  refresh_token: z.string().min(1),
  expires_at: z.number().finite(),
  scope: z.string(),
});
export const tokenResponse = z.object({
  access_token: z.string().min(1),
  refresh_token: z.string().optional(),
  expires_in: z.number().positive().optional(),
  scope: z.string().optional(),
});
export async function googleJson(url: string, token: string): Promise<unknown> {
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
  const generation = connectionGeneration.parse(connection.generation);
  const tokens = googleTokens.parse(
    await decrypt(z.string().parse(connection.encrypted_tokens), env.TOKEN_KEY),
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
  const next = tokenResponse.parse(await r.json());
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
  if (
    !rows[0] ||
    connectionGeneration.parse(rows[0].generation) !== generation
  ) {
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
  const msg = z
    .object({
      id: z.string(),
      threadId: z.string().optional(),
      snippet: z.string().optional(),
      payload: z
        .object({
          headers: z
            .array(z.object({ name: z.string(), value: z.string() }))
            .optional(),
        })
        .optional(),
    })
    .parse(
      await googleJson(
        "https://gmail.googleapis.com/gmail/v1/users/me/messages/" +
          messageId +
          "?format=metadata&metadataHeaders=From&metadataHeaders=Subject&metadataHeaders=Date",
        token,
      ),
    );
  const header = (name: string) =>
    String(
      msg.payload?.headers?.find(
        (h) => h.name.toLowerCase() === name.toLowerCase(),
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
