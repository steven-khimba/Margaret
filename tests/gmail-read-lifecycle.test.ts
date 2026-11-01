import { expect, it, vi } from "vitest";
import { z } from "zod";
import { encrypt } from "../apps/api/src/providers";
import { workspace } from "./helpers/workspace";

const key = btoa(String.fromCharCode(...new Uint8Array(32).fill(4)));
function barrier() {
  let release: () => void = () => {};
  const promise = new Promise<void>((resolve) => {
    release = resolve;
  });
  return { promise, release: () => release() };
}
const metadata = {
  id: "selected-message",
  snippet: "Private customer enquiry",
  payload: {
    headers: [
      { name: "From", value: "Customer <customer@example.test>" },
      { name: "Subject", value: "Painting enquiry" },
    ],
  },
};
async function connect(
  w: Awaited<ReturnType<typeof workspace>>,
  expired = false,
) {
  await w.db.query(
    "INSERT INTO connections(business_id,provider,encrypted_tokens,external_id) VALUES('local-business','google',$1,'owner@example.test') ON CONFLICT(business_id,provider) DO UPDATE SET encrypted_tokens=excluded.encrypted_tokens,generation=gen_random_uuid()::text",
    [
      await encrypt(
        {
          access_token: "test-access",
          refresh_token: "test-refresh",
          expires_at: Date.now() + (expired ? -60000 : 3600000),
          scope: "https://www.googleapis.com/auth/gmail.readonly",
        },
        key,
      ),
    ],
  );
}
const modes = [
  { operation: "import", reconnect: false },
  { operation: "import", reconnect: true },
  { operation: "list", reconnect: false },
  { operation: "list", reconnect: true },
  { operation: "list_metadata", reconnect: false },
  { operation: "list_metadata", reconnect: true },
] as const;
it.each(modes)(
  "fences an in-flight $operation after disconnect (reconnect=$reconnect)",
  async ({ operation, reconnect }) => {
    const w = await workspace({ TOKEN_KEY: key });
    const entered = barrier(),
      resume = barrier();
    await connect(w);
    let metadataCalls = 0;
    const provider = vi
      .spyOn(globalThis, "fetch")
      .mockImplementation(async (url) => {
        const listing = String(url).includes("/messages?");
        if (operation === "list_metadata" && listing) {
          return Response.json({ messages: [{ id: metadata.id }] });
        }
        if (!listing) {
          metadataCalls++;
        }
        entered.release();
        await resume.promise;
        return Response.json(
          listing ? { messages: [{ id: metadata.id }] } : metadata,
        );
      });
    try {
      const pending = w.request(
        operation === "import"
          ? "/api/gmail/messages/selected-message/import"
          : "/api/gmail/messages",
        operation === "import" ? "POST" : "GET",
      );
      await entered.promise;
      expect(
        (await w.request("/api/connections/google", "DELETE")).status,
      ).toBe(200);
      if (reconnect) {
        await connect(w);
      }
      resume.release();
      const result = await pending;
      expect(result.status).toBe(409);
      expect(await result.text()).not.toContain(metadata.snippet);
      expect((await w.db.query("SELECT * FROM jobs")).rows).toHaveLength(0);
      expect((await w.db.query("SELECT * FROM notes")).rows).toHaveLength(0);
      expect(
        (
          await w.db.query(
            "SELECT * FROM audit WHERE kind='gmail.enquiry_imported'",
          )
        ).rows,
      ).toHaveLength(0);
      if (operation === "list") {
        expect(metadataCalls).toBe(0);
      }
    } finally {
      resume.release();
      provider.mockRestore();
      await w.close();
    }
  },
);

it("refresh preserves consent generation and ordinary list/import retries still work", async () => {
  const w = await workspace({
    TOKEN_KEY: key,
    GOOGLE_CLIENT_ID: "client",
    GOOGLE_CLIENT_SECRET: "secret",
  });
  await connect(w, true);
  const generation = z.object({ generation: z.string() });
  const before = generation.parse(
    (await w.db.query("SELECT generation FROM connections")).rows[0],
  ).generation;
  const provider = vi
    .spyOn(globalThis, "fetch")
    .mockImplementation(async (url) =>
      Response.json(
        String(url).includes("oauth2.googleapis.com")
          ? { access_token: "refreshed", expires_in: 3600 }
          : String(url).includes("/messages?")
            ? { messages: [{ id: metadata.id }] }
            : metadata,
      ),
    );
  try {
    expect((await w.request("/api/gmail/messages")).status).toBe(200);
    const first = await w.request(
      "/api/gmail/messages/selected-message/import",
      "POST",
    );
    const retry = await w.request(
      "/api/gmail/messages/selected-message/import",
      "POST",
    );
    expect(first.status).toBe(201);
    expect(retry.status).toBe(201);
    expect(z.object({ id: z.string() }).parse(await retry.json()).id).toBe(
      z.object({ id: z.string() }).parse(await first.json()).id,
    );
    expect(
      generation.parse(
        (await w.db.query("SELECT generation FROM connections")).rows[0],
      ).generation,
    ).toBe(before);
    expect((await w.db.query("SELECT * FROM jobs")).rows).toHaveLength(1);
    expect(
      (
        await w.db.query(
          "SELECT * FROM audit WHERE kind='gmail.enquiry_imported'",
        )
      ).rows,
    ).toHaveLength(1);
  } finally {
    provider.mockRestore();
    await w.close();
  }
});
