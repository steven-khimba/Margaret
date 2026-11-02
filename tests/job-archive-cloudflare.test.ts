import { expect, it } from "vitest";
import { z } from "zod";
import { jobRecord } from "../packages/domain/src/contracts";
import { cloudflareWorkspace } from "./helpers/cloudflare";

it("adds archive support to retained private jobs and replays safely after object eviction", async () => {
  const f = await cloudflareWorkspace();
  try {
    const owner = await f.login();
    const bid = z.object({ id: z.string() }).parse(
      await (
        await owner.request("/api/businesses", "POST", {
          name: "Archive fixture",
          country: "IE",
        })
      ).json(),
    ).id;
    const request = (path: string, method = "GET", body?: unknown) =>
      owner.request(path, method, body, bid);
    const job = jobRecord.parse(
      await (
        await request("/api/jobs", "POST", {
          customer: "Niamh Byrne",
          title: "Patio repair",
        })
      ).json(),
    );
    await request(`/api/jobs/${job.id}/notes`, "POST", {
      customerId: job.customer_id,
      contextVersion: job.context_version,
      text: "Preserved site note",
    });
    const storage = await f.mf.unsafeGetDurableObjectStorage(
      "margaret-test",
      "BusinessWorkspace",
      { name: bid },
    );
    await storage.exec("ALTER TABLE jobs DROP COLUMN archived_at");
    const input = {
      operation: crypto.randomUUID(),
      customerId: job.customer_id,
      contextVersion: job.context_version,
      version: job.version,
      archived: true,
    };
    const response = await request(
      `/api/jobs/${job.id}/archive`,
      "POST",
      input,
    );
    expect(response.status, await response.clone().text()).toBe(200);
    const archived = jobRecord.parse(await response.json());
    expect(
      z
        .object({ jobs: z.array(jobRecord) })
        .parse(await (await request("/api/bootstrap")).json()).jobs,
    ).toEqual([]);
    expect(
      z
        .array(jobRecord)
        .parse(await (await request("/api/jobs?archived=true")).json())
        .map((j) => j.id),
    ).toEqual([job.id]);
    const other = await f.login();
    expect(
      (await other.request(`/api/jobs/${job.id}/archive`, "POST", input, bid))
        .status,
    ).toBe(403);
    expect(
      (await other.request("/api/jobs?archived=true", "GET", undefined, bid))
        .status,
    ).toBe(403);
    const restored = jobRecord.parse(
      await (
        await request(`/api/jobs/${job.id}/archive`, "POST", {
          ...input,
          operation: crypto.randomUUID(),
          version: archived.version,
          archived: false,
        })
      ).json(),
    );
    await f.mf.unsafeEvictDurableObject("margaret-test", "BusinessWorkspace", {
      name: bid,
    });
    expect(
      jobRecord.parse(
        await (
          await request(`/api/jobs/${job.id}/archive`, "POST", input)
        ).json(),
      ),
    ).toEqual(archived);
    const detail = z
      .object({
        archived_at: z.null(),
        version: z.number(),
        notes: z.array(z.object({ body: z.string() })),
      })
      .parse(await (await request(`/api/jobs/${job.id}`)).json());
    expect(detail.version).toBe(restored.version);
    expect(detail.notes[0]?.body).toBe("Preserved site note");
  } finally {
    await f.close();
  }
}, 30000);
