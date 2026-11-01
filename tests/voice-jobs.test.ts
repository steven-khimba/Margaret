import { describe, expect, it } from "vitest";
import { createApp } from "../apps/api/src/server";
import { workspace } from "./helpers/workspace";
import { jobRecord } from "../packages/domain/src/contracts";

describe("Confirmed voice job creation", () => {
  it("requires explicit confirmation, binds retries to exact details and caller, and commits one audit and job", async () => {
    const f = await workspace();
    const operation = crypto.randomUUID();
    const job = {
      customer: "Test customer",
      title: "Garden gate",
      site: "Test cottage",
      trade: "painting",
    };
    try {
      const path = "/api/voice/jobs";
      expect((await f.request(path, "POST", { operation, job })).status).toBe(
        400,
      );
      expect(
        (await f.request(path, "POST", { operation, confirmed: false, job }))
          .status,
      ).toBe(400);
      expect(
        (
          await f.request(path, "POST", {
            operation,
            confirmed: true,
            job: { ...job, price: 100 },
          })
        ).status,
      ).toBe(400);
      expect((await f.db.query("SELECT id FROM jobs")).rows).toHaveLength(0);
      const body = { operation, confirmed: true, job };
      const replies = await Promise.all([
        f.request(path, "POST", body),
        f.request(path, "POST", body),
      ]);
      expect(replies.map((r) => r.status)).toEqual([201, 201]);
      const first = jobRecord.parse(await replies[0]?.json());
      expect(jobRecord.parse(await replies[1]?.json()).id).toBe(first.id);
      expect(
        (
          await f.request(path, "POST", {
            ...body,
            job: { ...job, title: "Different job" },
          })
        ).status,
      ).toBe(409);
      expect(
        (
          await f.db.query("SELECT id FROM jobs WHERE business_id=$1", [
            "local-business",
          ])
        ).rows,
      ).toHaveLength(1);
      expect(
        (
          await f.db.query("SELECT id FROM jobs WHERE business_id=$1", [
            "other-business",
          ])
        ).rows,
      ).toHaveLength(0);
      expect(
        (await f.db.query("SELECT id FROM audit WHERE kind='job.created'"))
          .rows,
      ).toHaveLength(1);
      await f.db.query(
        "INSERT INTO memberships VALUES('local-business','colleague','admin')",
      );
      const other = createApp({
        db: f.db,
        local: true,
        env: {},
        publicUrl: "http://localhost",
        authenticate: async () => "colleague",
      });
      const request = (app: ReturnType<typeof createApp>) =>
        app.request("http://localhost" + path, {
          method: "POST",
          headers: {
            Authorization: "Bearer fixture",
            "Content-Type": "application/json",
          },
          body: JSON.stringify(body),
        });
      expect((await request(other)).status).toBe(409);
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
      expect((await request(crew)).status).toBe(403);
      const anonymous = createApp({
        db: f.db,
        local: true,
        env: {},
        publicUrl: "http://localhost",
        authenticate: async () => null,
      });
      expect((await request(anonymous)).status).toBe(401);
    } finally {
      await f.close();
    }
  });
});
