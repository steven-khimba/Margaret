import { afterAll, beforeAll, it, expect, vi } from "vitest";
import { readFile } from "node:fs/promises";
import { workspace } from "./helpers/workspace";
import { encrypt } from "../apps/api/src/providers";
import { required } from "../packages/domain/src/required";
let w: Awaited<ReturnType<typeof workspace>>;
const key = btoa(String.fromCharCode(...new Uint8Array(32).fill(9)));
beforeAll(async () => {
  w = await workspace({ OPENAI_API_KEY: "test-key", TOKEN_KEY: key });
  const roles = await readFile(
    new URL("../packages/db/roles.sql", import.meta.url),
    "utf8",
  );
  await w.pg.exec(roles);
  await w.pg.exec(roles);
  await w.pg.exec("SET SESSION AUTHORIZATION margaret_runtime");
}, 30000);
afterAll(async () => {
  await w.pg.exec("RESET SESSION AUTHORIZATION");
  await w.close();
});
it("runtime role can run the full enquiry-to-completion journey under RLS", async () => {
  const job = await w.createJob();
  expect(
    (
      await w.request(`/api/jobs/${job.id}/notes`, "POST", {
        text: "Prepare surfaces",
        customerId: job.customer_id,
        contextVersion: job.context_version,
      })
    ).status,
  ).toBe(201);
  const published = await w.approve(await w.propose(job.id));
  expect((await w.app.request(w.quoteUrl(published))).status).toBe(200);
  expect((await w.accept(w.quoteUrl(published))).status).toBe(303);
  let current = await w.readJob(job.id);
  expect(current.status).toBe("accepted");
  expect(
    (
      await w.request(`/api/jobs/${job.id}`, "PATCH", {
        version: current.version,
        status: "in_progress",
      })
    ).status,
  ).toBe(200);
  current = await w.readJob(job.id);
  expect(
    (
      await w.request(`/api/jobs/${job.id}`, "PATCH", {
        version: current.version,
        status: "completed",
      })
    ).status,
  ).toBe(200);
  expect((await w.accept(w.quoteUrl(published))).status).toBe(303);
  expect((await w.db.query("SELECT * FROM jobs")).rows).toHaveLength(0);
  expect(
    (
      await w.request("/api/bootstrap", "GET", undefined, {
        "X-Business-Id": "other-business",
      })
    ).status,
  ).toBe(403);
});
it("runtime business-row locks support AI reservations and Gmail imports", async () => {
  await w.db.transaction(async (tx) => {
    await tx.query(
      "SELECT set_config('app.business_id','local-business',true)",
    );
    await tx.query(
      "INSERT INTO connections(business_id,provider,encrypted_tokens) VALUES('local-business','google',$1)",
      [
        await encrypt(
          {
            access_token: "test-access",
            refresh_token: "test-refresh",
            expires_at: Date.now() + 3600000,
            scope: "https://www.googleapis.com/auth/gmail.readonly",
          },
          key,
        ),
      ],
    );
  });
  const provider = vi
    .spyOn(globalThis, "fetch")
    .mockImplementation(async (url) => {
      if (String(url).includes("openai.com")) {
        return Response.json({
          output: [
            {
              content: [{ type: "output_text", text: "Job notes are ready." }],
            },
          ],
        });
      }
      return Response.json({
        id: "role-message",
        threadId: "thread",
        snippet: "Paint the kitchen",
        payload: {
          headers: [
            { name: "From", value: "Customer <customer@example.test>" },
            { name: "Subject", value: "Kitchen enquiry" },
          ],
        },
      });
    });
  try {
    expect(
      (
        await w.request(
          "/api/assistant",
          "POST",
          { message: "What needs attention?" },
          { "Idempotency-Key": "role-ai" },
        )
      ).status,
    ).toBe(200);
    expect(
      (await w.request("/api/gmail/messages/role-message/import", "POST"))
        .status,
    ).toBe(201);
    expect((await w.request("/api/connections/google", "DELETE")).status).toBe(
      200,
    );
  } finally {
    provider.mockRestore();
  }
});
it("runtime cannot change business settings, read token mappings or own privileged functions", async () => {
  await expect(
    w.db.query(
      "UPDATE businesses SET name='not allowed' WHERE id='local-business'",
    ),
  ).rejects.toThrow("permission denied");
  await expect(w.db.query("SELECT * FROM quote_access_tokens")).rejects.toThrow(
    "permission denied",
  );
  await expect(w.db.query("SET ROLE margaret_quote_owner")).rejects.toThrow(
    "permission denied",
  );
  const role = required(
    (
      await w.db.query(
        "SELECT rolsuper,rolbypassrls,rolcanlogin FROM pg_roles WHERE rolname=current_user",
      )
    ).rows[0],
  );
  expect(role.rolsuper).toBe(false);
  expect(role.rolbypassrls).toBe(false);
  expect(role.rolcanlogin).toBe(false);
});
