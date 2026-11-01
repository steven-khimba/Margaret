import { required } from "../../../packages/domain/src/required";
import { z } from "zod";
import { type Services, id, fail } from "./context";
export function registerRecords(services: Services) {
  const { app, scoped, audit, office } = services;
  app.post("/api/memories", async (c) => {
    const p = c.get("principal");
    if (p.role !== "owner") {
      fail(403, "Owner access required");
    }
    const input = z
      .object({
        body: z.string().trim().min(1).max(2000),
        kind: z.enum(["fact", "preference", "procedure"]),
        confirmed: z.literal(true),
      })
      .parse(await c.req.json());
    return c.json(
      await scoped(p, async (tx) => {
        const { rows } = await tx.query(
          "INSERT INTO memories(id,business_id,kind,body,source,confirmed_by) VALUES($1,$2,$3,$4,'owner_instruction',$5) RETURNING *",
          [id(), p.businessId, input.kind, input.body, p.userId],
        );
        await audit(tx, p, "memory.confirmed", required(rows[0]).id);
        return rows[0];
      }),
      201,
    );
  });
  app.delete("/api/memories/:id", async (c) => {
    const p = c.get("principal");
    if (p.role !== "owner") {
      fail(403, "Owner access required");
    }
    await scoped(p, async (tx) => {
      await tx.query("DELETE FROM memories WHERE id=$1 AND business_id=$2", [
        c.req.param("id"),
        p.businessId,
      ]);
      await audit(tx, p, "memory.forgotten", c.req.param("id"));
    });
    return c.json({ ok: true });
  });
  app.get("/api/export", async (c) => {
    const p = c.get("principal");
    if (p.role !== "owner") {
      fail(403, "Owner access required");
    }
    return c.json(
      await scoped(p, async (tx) => {
        const result: Record<string, unknown> = {};
        for (const table of [
          "jobs",
          "notes",
          "quotes",
          "actions",
          "audit",
          "memories",
          "usage_ledger",
        ]) {
          result[table] = (
            await tx.query(`SELECT * FROM ${table} WHERE business_id=$1`, [
              p.businessId,
            ])
          ).rows;
        }
        return result;
      }),
    );
  });
  app.get("/api/audit", async (c) => {
    const p = c.get("principal");
    office(p);
    return c.json(
      await scoped(
        p,
        async (tx) =>
          (
            await tx.query(
              "SELECT * FROM audit WHERE business_id=$1 ORDER BY created_at DESC LIMIT 100",
              [p.businessId],
            )
          ).rows,
      ),
    );
  });
}
