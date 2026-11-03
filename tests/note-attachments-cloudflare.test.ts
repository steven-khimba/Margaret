import { expect, it } from "vitest";
import { z } from "zod";
import { cloudflareWorkspace } from "./helpers/cloudflare";
import { jobRecord, jobDetail } from "../packages/domain/src/contracts";
import { noteRecord } from "../packages/domain/src/notes";

it("upgrades retained SQLite notes and preserves a 5 MB attachment across eviction and replay", async () => {
  const f = await cloudflareWorkspace();
  try {
    const owner = await f.login();
    const bid = z.object({ id: z.string() }).parse(
      await (
        await owner.request("/api/businesses", "POST", {
          name: "Attachment fixture",
          country: "IE",
        })
      ).json(),
    ).id;
    const request = (
      path: string,
      method = "GET",
      body?: unknown,
      extra: Record<string, string> = {},
    ) => owner.request(path, method, body, bid, extra);
    const job = jobRecord.parse(
      await (
        await request("/api/jobs", "POST", {
          customer: "Public venue",
          title: "Gate measurements",
        })
      ).json(),
    );
    await request(`/api/jobs/${job.id}/notes`, "POST", {
      customerId: job.customer_id,
      contextVersion: job.context_version,
      text: "Retained text note",
    });
    const storage = await f.mf.unsafeGetDurableObjectStorage(
      "margaret-test",
      "BusinessWorkspace",
      { name: bid },
    );
    await storage.exec("DROP TABLE note_file_chunks; DROP TABLE note_files;");
    const data = new Uint8Array(5 * 1024 * 1024).fill(97);
    // ASCII fixture avoids allocating a million-character rope in the test client.
    const encoded = btoa("a".repeat(data.length));
    const operation = crypto.randomUUID();
    const input = {
      customerId: job.customer_id,
      contextVersion: job.context_version,
      text: "",
      attachments: [
        {
          id: crypto.randomUUID(),
          name: "Site survey.bin",
          contentType: "application/octet-stream",
          byteCount: data.length,
          dataBase64: encoded,
        },
      ],
    };
    const response = await request(`/api/jobs/${job.id}/notes`, "POST", input, {
      "Idempotency-Key": operation,
    });
    expect(response.status, await response.clone().text()).toBe(201);
    const note = noteRecord.parse(await response.json());
    const attached = z.string().parse(note.attachments?.[0]?.id);
    const detail = jobDetail.parse(
      await (await request(`/api/jobs/${job.id}`)).json(),
    );
    expect(detail.notes).toHaveLength(2);
    expect(detail.notes.some((n) => n.body === "Retained text note")).toBe(
      true,
    );
    await f.mf.unsafeEvictDurableObject("margaret-test", "BusinessWorkspace", {
      name: bid,
    });
    const retry = await request(`/api/jobs/${job.id}/notes`, "POST", input, {
      "Idempotency-Key": operation,
    });
    expect(await retry.json()).toEqual(note);
    const downloaded = await request(
      `/api/jobs/${job.id}/notes/${note.id}/files/${attached}`,
    );
    expect(downloaded.status).toBe(200);
    // Native exact-byte comparison avoids blocking the local HTTP dispatcher over millions of values.
    expect(Buffer.from(await downloaded.arrayBuffer()).equals(data)).toBe(true);
    const foreign = await f.login();
    expect(
      (
        await foreign.request(
          `/api/jobs/${job.id}/notes/${note.id}/files/${attached}`,
          "GET",
          undefined,
          bid,
        )
      ).status,
    ).toBe(403);
  } finally {
    await f.close();
  }
}, 20000);
