import { z } from "zod";
import { type Services, fail } from "./context";
import { learningContext } from "../../../packages/domain/src/learning";
import { resolveScope } from "./learning-context";
export function registerHistory({ app, scoped, audit }: Services) {
  app.use("/api/conversations/*", async (c, next) => {
    if (c.get("principal").role !== "owner") {
      fail(403, "Owner access required");
    }
    return next();
  });
  app.get("/api/conversations", async (c) => {
    const p = c.get("principal");
    if (p.role !== "owner") {
      fail(403, "Owner access required");
    }
    const input = learningContext.parse({
      ...(c.req.query("customerId")
        ? { customerId: c.req.query("customerId") }
        : {}),
      ...(c.req.query("jobId") ? { jobId: c.req.query("jobId") } : {}),
    });
    const offset = z.coerce
      .number()
      .int()
      .min(0)
      .max(100000)
      .parse(c.req.query("offset") || 0);
    return c.json(
      await scoped(p, async (tx) => {
        const scope = await resolveScope(tx, p, input);
        return (
          await tx.query(
            "SELECT id,channel,complete,excluded,scope_id,created_at,version FROM conversations WHERE business_id=$1 AND owner_id=$2 AND scope_id=$3 AND scope_generation=$4 ORDER BY created_at DESC,id DESC LIMIT 50 OFFSET $5",
            [p.businessId, p.userId, scope.id, scope.generation, offset],
          )
        ).rows;
      }),
    );
  });
  app.get("/api/conversations/:id", async (c) => {
    const p = c.get("principal");
    return c.json(
      await scoped(p, async (tx) => {
        const chat =
          (
            await tx.query(
              "SELECT * FROM conversations WHERE business_id=$1 AND owner_id=$2 AND id=$3",
              [p.businessId, p.userId, c.req.param("id")],
            )
          ).rows[0] ?? fail(404, "Conversation not found");
        return {
          ...chat,
          items: (
            await tx.query(
              "SELECT id,speaker,body,start_ms,end_ms,created_at FROM conversation_items WHERE business_id=$1 AND conversation_id=$2 ORDER BY coalesce(start_ms,0),created_at,id LIMIT 2000",
              [p.businessId, c.req.param("id")],
            )
          ).rows,
        };
      }),
    );
  });
  app.patch("/api/conversations/:id", async (c) => {
    const p = c.get("principal");
    const input = z
      .object({
        version: z.number().int().positive(),
        excludeLearning: z.literal(true),
      })
      .strict()
      .parse(await c.req.json());
    return c.json(
      await scoped(p, async (tx) => {
        const rows = (
          await tx.query(
            "UPDATE conversations SET excluded=1,version=version+1 WHERE business_id=$1 AND owner_id=$2 AND id=$3 AND version=$4 RETURNING id",
            [p.businessId, p.userId, c.req.param("id"), input.version],
          )
        ).rows;
        if (!rows.length) {
          fail(409, "Conversation changed. Refresh before editing.");
        }
        await tx.query(
          "DELETE FROM learning_sources WHERE business_id=$1 AND conversation_id=$2",
          [p.businessId, c.req.param("id")],
        );
        return { ok: true };
      }),
    );
  });
  app.delete("/api/conversations/:id", async (c) => {
    const p = c.get("principal");
    const input = z
      .object({
        version: z.number().int().positive(),
        removeMemories: z.boolean().default(false),
      })
      .strict()
      .parse(await c.req.json());
    return c.json(
      await scoped(p, async (tx) => {
        const chat = (
          await tx.query(
            "SELECT id FROM conversations WHERE business_id=$1 AND owner_id=$2 AND id=$3 AND version=$4 FOR UPDATE",
            [p.businessId, p.userId, c.req.param("id"), input.version],
          )
        ).rows[0];
        if (!chat) {
          fail(409, "Conversation changed. Refresh before deleting.");
        }
        if (input.removeMemories) {
          // Use the normal forget operation separately for confirmed memories.
          await tx.query(
            "DELETE FROM memories WHERE business_id=$1 AND status<>'confirmed' AND id IN (SELECT e.memory_id FROM learning_evidence e JOIN learning_sources s ON s.id=e.source_id AND s.business_id=e.business_id WHERE s.business_id=$1 AND s.conversation_id=$2)",
            [p.businessId, c.req.param("id")],
          );
        }
        await tx.query(
          "DELETE FROM assistant_tasks WHERE business_id=$1 AND operation_id IN (SELECT substr(event_key,1,length(event_key)-6) FROM conversation_items WHERE business_id=$1 AND conversation_id=$2 AND speaker='owner')",
          [p.businessId, c.req.param("id")],
        );
        await tx.query(
          "DELETE FROM conversations WHERE business_id=$1 AND id=$2",
          [p.businessId, c.req.param("id")],
        );
        await audit(tx, p, "conversation.deleted", c.req.param("id"));
        return { ok: true };
      }),
    );
  });
}
