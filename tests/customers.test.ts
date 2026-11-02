import { describe, expect, it } from "vitest";
import { z } from "zod";
import {
  CustomerInput,
  customerPhone,
  customerRecord,
} from "../packages/domain/src/customers";
import { createApp } from "../apps/api/src/server";
import { workspace } from "./helpers/workspace";

describe("customer contact details", () => {
  it("normalizes dialable numbers without accepting URLs, extensions or incomplete local numbers", () => {
    expect(customerPhone("087 123 4567", "IE")).toBe("+353871234567");
    expect(customerPhone("07700 900123", "GB")).toBe("+447700900123");
    expect(customerPhone("00353 (0)87-123-4567", "GB")).toBe("+353871234567");
    expect(customerPhone("+39 06 6982", "IE")).toBe("+39066982");
    expect(customerPhone("", "IE")).toBe("");
    for (const value of [
      "12345",
      "12345678",
      "+1;ext=2",
      "tel:+353871234567",
      "+353+871234567",
      "0871234567\n",
    ]) {
      expect(customerPhone(value, "IE")).toBeUndefined();
    }
    expect(
      CustomerInput.safeParse({ name: "Mary", site: "x".repeat(501) }).success,
    ).toBe(false);
  });

  it("updates the same customer and linked job labels while preserving job addresses, notes and context", async () => {
    const f = await workspace();
    try {
      const job = await f.createJob();
      const other = await f.createJob();
      const before = customerRecord.parse(
        await (await f.request(`/api/customers/${job.customer_id}`)).json(),
      );
      await f.request(`/api/jobs/${job.id}/notes`, "POST", {
        text: "Keep the old gate",
        customerId: job.customer_id,
        contextVersion: 1,
      });
      const input = {
        name: "Mary Byrne",
        email: "mary@example.test",
        phone: "087 123 4567",
        site: "New customer address",
        version: before.version,
      };
      const path = `/api/customers/${job.customer_id}`;
      const response = await f.request(path, "PATCH", input);
      expect(response.status).toBe(200);
      const saved = customerRecord.parse(await response.json());
      expect(saved).toEqual({
        ...input,
        id: job.customer_id,
        phone: "+353871234567",
        version: 2,
      });
      const detail = z
        .object({
          customer_id: z.string(),
          customer: z.string(),
          site: z.string(),
          context_version: z.number(),
          notes: z.array(z.object({ body: z.string() })),
        })
        .parse(await (await f.request(`/api/jobs/${job.id}`)).json());
      expect(detail).toMatchObject({
        customer_id: job.customer_id,
        customer: "Mary Byrne",
        site: "",
        context_version: 1,
        notes: [{ body: "Keep the old gate" }],
      });
      expect((await f.readJob(other.id)).version).toBe(1);

      const nextJob = z
        .object({ id: z.string(), customer: z.string(), email: z.string() })
        .parse(
          await (
            await f.request("/api/jobs", "POST", {
              customer: "Untrusted copied name",
              customerId: job.customer_id,
              email: "wrong@example.test",
              title: "Another job",
              trade: "painting",
            })
          ).json(),
        );
      expect(nextJob).toMatchObject({
        customer: input.name,
        email: input.email,
      });
      expect(
        (
          await f.request(`/api/jobs/${other.id}/customer`, "POST", {
            customerId: job.customer_id,
            version: 1,
          })
        ).status,
      ).toBe(200);
      expect(
        z
          .object({ email: z.string() })
          .parse(await (await f.request(`/api/jobs/${other.id}`)).json()).email,
      ).toBe(input.email);

      expect(
        (await f.request(path, "PATCH", { ...input, phone: "089 123 4567" }))
          .status,
      ).toBe(409);
      expect(
        (
          await f.request(path, "PATCH", {
            ...input,
            version: 2,
            phone: "not a number",
          })
        ).status,
      ).toBe(400);
      expect(
        customerRecord.parse(await (await f.request(path)).json()),
      ).toEqual(saved);
      const audit = await f.pg.query<{ detail: unknown }>(
        "SELECT detail FROM audit WHERE kind='customer.updated'",
      );
      expect(audit.rows).toEqual([{ detail: { version: 2 } }]);
      const cleared = await f.request(path, "PATCH", {
        ...input,
        version: 2,
        phone: "",
        email: "",
        site: "",
      });
      expect(customerRecord.parse(await cleared.json())).toMatchObject({
        phone: "",
        email: "",
        site: "",
        version: 3,
      });
    } finally {
      await f.close();
    }
  });

  it("keeps same-name records separate and rejects another tenant, missing records and crew writes", async () => {
    const f = await workspace();
    try {
      const job = await f.createJob();
      const path = `/api/customers/${job.customer_id}`;
      const input = {
        name: "Test customer",
        email: "",
        phone: "+447700900123",
        site: "",
        version: 1,
      };
      const separate = await f.request(
        "/api/customers",
        "POST",
        inputWithoutVersion(input),
      );
      expect(separate.status).toBe(201);
      const second = customerRecord.parse(await separate.json());
      expect(second.id).not.toBe(job.customer_id);
      expect(
        (
          await f.request(path, "PATCH", input, {
            "X-Business-Id": "other-business",
          })
        ).status,
      ).toBe(403);
      expect(
        (await f.request("/api/customers/missing", "PATCH", input)).status,
      ).toBe(404);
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
      for (const method of ["GET", "PATCH"]) {
        const denied = await crew.request("http://localhost" + path, {
          method,
          headers: {
            Authorization: "Bearer fixture",
            "Content-Type": "application/json",
          },
          ...(method === "PATCH" ? { body: JSON.stringify(input) } : {}),
        });
        expect(denied.status).toBe(403);
      }
      expect(
        customerRecord.parse(await (await f.request(path)).json()).phone,
      ).toBe("");
      expect(
        customerRecord.parse(
          await (await f.request(`/api/customers/${second.id}`)).json(),
        ),
      ).toEqual(second);
    } finally {
      await f.close();
    }
  });
});

function inputWithoutVersion(input: {
  name: string;
  email: string;
  phone: string;
  site: string;
}) {
  return {
    name: input.name,
    email: input.email,
    phone: input.phone,
    site: input.site,
  };
}
