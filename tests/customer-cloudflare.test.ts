import { expect, it } from "vitest";
import { z } from "zod";
import { customerRecord } from "../packages/domain/src/customers";
import { cloudflareWorkspace } from "./helpers/cloudflare";

it("retains existing private SQLite records when enabling phone details and isolates contact edits", async () => {
  const runtime = await cloudflareWorkspace();
  try {
    const owner = await runtime.login();
    const bid = z.object({ id: z.string() }).parse(
      await (
        await owner.request("/api/businesses", "POST", {
          name: "Contacts fixture",
          country: "IE",
        })
      ).json(),
    ).id;
    const request = (path: string, method = "GET", body?: unknown) =>
      owner.request(path, method, body, bid);
    const job = z.object({ id: z.string(), customer_id: z.string() }).parse(
      await (
        await request("/api/jobs", "POST", {
          customer: "Original customer",
          title: "Paint gate",
          trade: "painting",
          site: "Original job address",
        })
      ).json(),
    );
    const storage = await runtime.mf.unsafeGetDurableObjectStorage(
      "margaret-test",
      "BusinessWorkspace",
      { name: bid },
    );
    // Reproduce an already-initialized workspace from before the phone column existed.
    await storage.exec("ALTER TABLE customers DROP COLUMN phone");
    const path = `/api/customers/${job.customer_id}`;
    const before = customerRecord.parse(await (await request(path)).json());
    expect(before).toMatchObject({
      name: "Original customer",
      phone: "",
      site: "Original job address",
      version: 1,
    });
    const input = {
      name: "Corrected customer",
      phone: "087 123 4567",
      email: "fixture@example.test",
      site: "Customer home address",
      version: 1,
    };
    const saved = await request(path, "PATCH", input);
    expect(saved.status).toBe(200);
    expect(customerRecord.parse(await saved.json())).toMatchObject({
      ...input,
      phone: "+353871234567",
      version: 2,
    });
    expect((await request(path, "PATCH", input)).status).toBe(409);
    const detail = z
      .object({
        customer: z.string(),
        site: z.string(),
        customer_id: z.string(),
        context_version: z.number(),
      })
      .parse(await (await request(`/api/jobs/${job.id}`)).json());
    expect(detail).toMatchObject({
      customer: input.name,
      site: "Original job address",
      customer_id: job.customer_id,
      context_version: 1,
    });
    const other = await runtime.login();
    const otherId = z.object({ id: z.string() }).parse(
      await (
        await other.request("/api/businesses", "POST", {
          name: "Other business",
          country: "GB",
        })
      ).json(),
    ).id;
    expect((await other.request(path, "GET", undefined, otherId)).status).toBe(
      404,
    );
    expect(
      (await other.request(path, "PATCH", { ...input, version: 2 }, otherId))
        .status,
    ).toBe(404);
    expect(customerRecord.parse(await (await request(path)).json()).name).toBe(
      input.name,
    );
  } finally {
    await runtime.close();
  }
}, 60000);
