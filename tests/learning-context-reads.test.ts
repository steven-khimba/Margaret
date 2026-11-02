import { expect, it } from "vitest";
import { workspace } from "./helpers/workspace";
import {
  resolveScope,
  selectedContext,
} from "../apps/api/src/learning-context";

it("pins note reads to the selected customer even if relinking occurs between scope resolution and retrieval", async () => {
  const w = await workspace();
  const p = {
    businessId: "local-business",
    userId: "local-owner",
    role: "owner",
  } as const;
  try {
    const a = await w.createJob(),
      b = await w.createJob();
    const original = await resolveScope(w.db, p, { jobId: a.id });
    await w.request(`/api/jobs/${a.id}/notes`, "POST", {
      text: "A original note",
      customerId: a.customer_id,
      contextVersion: 1,
      excludeLearning: true,
    });
    await w.request(`/api/jobs/${a.id}/customer`, "POST", {
      customerId: b.customer_id,
      version: 1,
    });
    await w.request(`/api/jobs/${a.id}/notes`, "POST", {
      text: "B private note",
      customerId: b.customer_id,
      contextVersion: 2,
      excludeLearning: true,
    });
    const context = await selectedContext(w.db, p, original, "");
    expect(context.notes).toMatchObject([
      { body: "A original note", version: 1 },
    ]);
    expect(JSON.stringify(context)).not.toContain("B private note");
    expect(
      (
        await w.request(
          `/api/jobs/${a.id}?customerId=${a.customer_id}&contextVersion=1`,
        )
      ).status,
    ).toBe(409);
    const response = await w.request(
      `/api/jobs/${a.id}?customerId=${b.customer_id}&contextVersion=2`,
    );
    expect(response.status).toBe(200);
    expect(await response.text()).not.toContain("A original note");
  } finally {
    await w.close();
  }
});
