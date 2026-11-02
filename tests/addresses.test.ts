import { describe, expect, it } from "vitest";
import { z } from "zod";
import { createApp } from "../apps/api/src/server";
import { voiceSessionConfig } from "../apps/api/src/voice-session-config";
import { JobAddressInput } from "../packages/domain/src/address";
import { workspace } from "./helpers/workspace";

const address = "Leinster House, Kildare Street, Dublin 2, D02 XR20";
const savedAddress = z.object({ site: z.string(), version: z.number() });
describe("Job address ownership and updates", () => {
  it("saves only to the exact job and rejects stale versions, customers and other tenants", async () => {
    const f = await workspace();
    try {
      const job = await f.createJob();
      const other = await f.createJob();
      const input = {
        customerId: job.customer_id,
        contextVersion: job.context_version,
        version: 1,
        site: address,
      };
      const path = `/api/jobs/${job.id}/address`;
      const response = await f.request(path, "PATCH", input);
      expect(response.status).toBe(200);
      expect(savedAddress.parse(await response.json())).toEqual({
        site: address,
        version: 2,
      });
      expect(
        (await f.request(path, "PATCH", { ...input, site: "Stale" })).status,
      ).toBe(409);
      expect(
        (
          await f.request(path, "PATCH", {
            ...input,
            version: 2,
            customerId: other.customer_id,
          })
        ).status,
      ).toBe(409);
      expect(
        (
          await f.request(path, "PATCH", {
            ...input,
            version: 2,
            contextVersion: 2,
          })
        ).status,
      ).toBe(409);
      expect(
        (
          await f.request(path, "PATCH", input, {
            "X-Business-Id": "other-business",
          })
        ).status,
      ).toBe(403);
      const untouched = savedAddress.parse(
        await (await f.request(`/api/jobs/${other.id}`)).json(),
      );
      expect(untouched.site).toBe("");
      expect(untouched.version).toBe(1);
      const customer = await f.pg.query<{ site: string }>(
        "SELECT site FROM customers WHERE id=$1",
        [job.customer_id],
      );
      expect(customer.rows[0]?.site).toBe("");
      const clear = await f.request(path, "PATCH", {
        ...input,
        version: 2,
        site: "   ",
      });
      expect(savedAddress.parse(await clear.json())).toEqual({
        site: "",
        version: 3,
      });
      // Even a new job version cannot authorize an old customer context after relinking.
      expect(
        (
          await f.request(`/api/jobs/${job.id}/customer`, "POST", {
            customerId: other.customer_id,
            version: 3,
          })
        ).status,
      ).toBe(200);
      expect(
        (await f.request(path, "PATCH", { ...input, version: 4 })).status,
      ).toBe(409);
    } finally {
      await f.close();
    }
  });
  it("requires office membership and bounded runtime parsed input", async () => {
    const f = await workspace();
    try {
      const job = await f.createJob();
      const crew = createApp({
        db: f.db,
        local: true,
        env: {},
        publicUrl: "http://localhost",
        authenticate: async () => "local-owner",
        principal: {
          businessId: "local-business",
          userId: "local-owner",
          role: "crew",
        },
      });
      const input = {
        customerId: job.customer_id,
        contextVersion: 1,
        version: 1,
        site: address,
      };
      const path = `/api/jobs/${job.id}/address`;
      const response = await crew.request("http://localhost" + path, {
        method: "PATCH",
        headers: {
          Authorization: "Bearer fixture",
          "Content-Type": "application/json",
        },
        body: JSON.stringify(input),
      });
      expect(response.status).toBe(403);
      for (const invalid of [
        { ...input, site: "x".repeat(501) },
        { ...input, version: 0 },
        { ...input, contextVersion: -1 },
        { site: address },
        { ...input, businessId: "other-business" },
      ]) {
        expect(JobAddressInput.safeParse(invalid).success).toBe(false);
        expect((await f.request(path, "PATCH", invalid)).status).toBe(400);
      }
    } finally {
      await f.close();
    }
  });
});

describe("Voice address capability", () => {
  it("asks for Eircodes in both models, exposes strict lookup only to capable clients, and keeps review confirmation", () => {
    const legacy = voiceSessionConfig("fixture");
    expect(legacy.delegation.responses.tools.map((tool) => tool.name)).toEqual([
      "prepare_job",
    ]);
    expect(legacy.instructions).toContain("cannot look up addresses");
    const native = voiceSessionConfig("fixture", undefined, true);
    for (const instructions of [
      native.instructions,
      native.delegation.responses.instructions,
    ]) {
      expect(instructions).toContain(
        "ask whether the caller knows the Eircode",
      );
      expect(instructions).toContain("Never invent or guess");
      expect(instructions).toContain("ask for the full address manually");
      expect(instructions).toContain("never proves customer identity");
      expect(instructions).toContain("including the Eircode");
    }
    expect(native.delegation.responses.parallel_tool_calls).toBe(false);
    expect(
      native.delegation.responses.tools.find(
        (tool) => tool.name === "lookup_eircode",
      ),
    ).toMatchObject({
      strict: true,
      parameters: {
        additionalProperties: false,
        required: ["customer", "eircode"],
      },
    });
    expect(native.delegation.responses.tools[0]?.description).toContain(
      "Save job confirmation",
    );
  });
});
