import { z } from "zod";
export class ProviderUnavailable extends Error {
  constructor(provider: string) {
    super(`${provider} is not connected. No external action was performed.`);
  }
}
export async function digest(text: string) {
  return [
    ...new Uint8Array(
      await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text)),
    ),
  ]
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}
export function canonical(value: unknown): string {
  if (value === null || typeof value !== "object") {
    const serialized = JSON.stringify(value);
    if (serialized === undefined) {
      throw new Error("Value is not JSON serializable");
    }
    return serialized;
  }
  if (Array.isArray(value)) {
    return "[" + value.map(canonical).join(",") + "]";
  }
  return (
    "{" +
    Object.keys(value)
      .sort()
      .map(
        (k) =>
          JSON.stringify(k) +
          ":" +
          canonical(z.record(z.string(), z.unknown()).parse(value)[k]),
      )
      .join(",") +
    "}"
  );
}
export async function encrypt(value: unknown, secret: string) {
  const raw = Uint8Array.from(atob(secret), (c) => c.charCodeAt(0));
  if (raw.length !== 32) {
    throw new Error("TOKEN_KEY must be a base64 encoded 32-byte key");
  }
  const key = await crypto.subtle.importKey("raw", raw, "AES-GCM", false, [
    "encrypt",
  ]);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const body = await crypto.subtle.encrypt(
    { name: "AES-GCM", iv },
    key,
    new TextEncoder().encode(JSON.stringify(value)),
  );
  return JSON.stringify({
    v: 1,
    iv: btoa(String.fromCharCode(...iv)),
    body: btoa(String.fromCharCode(...new Uint8Array(body))),
  });
}
export async function googleSend(
  accessToken: string,
  raw: string,
): Promise<unknown> {
  const r = await fetch(
    "https://gmail.googleapis.com/gmail/v1/users/me/messages/send",
    {
      method: "POST",
      headers: {
        Authorization: `Bearer ${accessToken}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ raw }),
    },
  );
  if (!r.ok) {
    throw new Error(`Gmail rejected request (${r.status})`);
  }
  return r.json();
}
export async function xeroInvoices(
  accessToken: string,
  tenantId: string,
  invoices: unknown,
  key: string,
): Promise<unknown> {
  const r = await fetch("https://api.xero.com/api.xro/2.0/Invoices", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${accessToken}`,
      "Xero-tenant-id": tenantId,
      "Idempotency-Key": key,
      "Content-Type": "application/json",
      Accept: "application/json",
    },
    body: JSON.stringify({ Invoices: invoices }),
  });
  if (!r.ok) {
    throw new Error(`Xero rejected request (${r.status})`);
  }
  return r.json();
}
export async function decrypt(value: string, secret: string): Promise<unknown> {
  const stored = z
    .object({ v: z.literal(1), iv: z.string(), body: z.string() })
    .parse(JSON.parse(value));
  if (stored.v !== 1) {
    throw new Error("Unsupported token key version");
  }
  const bytes = (s: string) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    "raw",
    bytes(secret),
    "AES-GCM",
    false,
    ["decrypt"],
  );
  const result = await crypto.subtle.decrypt(
    { name: "AES-GCM", iv: bytes(stored.iv) },
    key,
    bytes(stored.body),
  );
  return JSON.parse(new TextDecoder().decode(result));
}
