import { expect, it } from "vitest";
import { z } from "zod";
import { cloudflareWorkspace } from "./helpers/cloudflare";
import { noteRecord } from "../packages/domain/src/notes";

it("migrates retained notes in private SQLite and isolates reviewed note changes", async () => {
  const f = await cloudflareWorkspace();
  try {
    const owner = await f.login();
    const bid = z.object({ id: z.string() }).parse(
      await (
        await owner.request("/api/businesses", "POST", {
          name: "Call notes fixture",
          country: "IE",
        })
      ).json(),
    ).id;
    const request = (path: string, method = "GET", body?: unknown) =>
      owner.request(path, method, body, bid);
    const job = z.object({ id: z.string(), customer_id: z.string() }).parse(
      await (
        await request("/api/jobs", "POST", {
          customer: "Niamh Byrne",
          title: "Patio repair",
        })
      ).json(),
    );
    const context = {
      jobId: job.id,
      customerId: job.customer_id,
      contextVersion: 1,
    };
    const note = noteRecord.parse(
      await (
        await request(`/api/jobs/${job.id}/notes`, "POST", {
          ...context,
          text: "Existing pilot note",
        })
      ).json(),
    );
    const storage = await f.mf.unsafeGetDurableObjectStorage(
      "margaret-test",
      "BusinessWorkspace",
      { name: bid },
    );
    await storage.exec("ALTER TABLE notes DROP COLUMN version");
    await storage.exec("ALTER TABLE notes DROP COLUMN status");
    const detail = z
      .object({ notes: z.array(noteRecord) })
      .parse(await (await request(`/api/jobs/${job.id}`)).json());
    expect(detail.notes[0]).toMatchObject({
      id: note.id,
      body: note.body,
      status: "active",
      version: 1,
    });
    const update = {
      operation: crypto.randomUUID(),
      confirmed: true,
      change: {
        ...context,
        action: "update",
        noteId: note.id,
        version: 1,
        text: "Updated from a call",
      },
    };
    const first = noteRecord.parse(
      await (await request("/api/voice/notes", "POST", update)).json(),
    );
    expect(first.version).toBe(2);
    expect(
      noteRecord.parse(
        await (await request("/api/voice/notes", "POST", update)).json(),
      ),
    ).toEqual(first);
    const other = await f.login();
    const otherBid = z.object({ id: z.string() }).parse(
      await (
        await other.request("/api/businesses", "POST", {
          name: "Separate workspace",
          country: "IE",
        })
      ).json(),
    ).id;
    expect(
      (
        await other.request(
          "/api/voice/notes",
          "POST",
          { ...update, operation: crypto.randomUUID() },
          otherBid,
        )
      ).status,
    ).toBe(404);
    const archive = {
      operation: crypto.randomUUID(),
      confirmed: true,
      change: { ...context, action: "archive", noteId: note.id, version: 2 },
    };
    expect(
      noteRecord.parse(
        await (await request("/api/voice/notes", "POST", archive)).json(),
      ).status,
    ).toBe("archived");
    expect(
      z
        .object({ notes: z.array(noteRecord) })
        .parse(await (await request(`/api/jobs/${job.id}`)).json()).notes,
    ).toEqual([]);
  } finally {
    await f.close();
  }
}, 60000);
