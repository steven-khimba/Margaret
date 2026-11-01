import { z } from "zod";
import { type Services, fail } from "./context";
import { learningContext } from "../../../packages/domain/src/learning";
import { resolveScope } from "./learning-context";
const archived =
  "c.scope_generation<>s.generation OR (s.job_id IS NOT NULL AND (j.id IS NULL OR s.customer_id<>j.customer_id OR s.id<>('job:'||j.id||':'||j.context_version)))";
export function registerHistory({ app, scoped, audit, office }: Services) {
  app.use("/api/conversations/*", async (c, next) => {
    office(c.get("principal"));
    return next();
  });
  app.get("/api/conversations", async (c) => {
    const p = c.get("principal");
    office(p);
    const input = learningContext.parse({
      ...(c.req.query("customerId")
        ? { customerId: c.req.query("customerId") }
        : {}),
      ...(c.req.query("jobId") ? { jobId: c.req.query("jobId") } : {}),
      ...(c.req.query("contextVersion")
        ? { contextVersion: Number(c.req.query("contextVersion")) }
        : {}),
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
            `SELECT c.id,c.channel,c.complete,c.excluded,c.scope_id,c.created_at,c.version,
             CASE WHEN ${archived} THEN 1 ELSE 0 END AS historical
             FROM conversations c JOIN learning_scopes s ON s.business_id=c.business_id AND s.id=c.scope_id
             LEFT JOIN jobs j ON j.business_id=s.business_id AND j.id=s.job_id
             WHERE c.business_id=$1 AND c.owner_id=$2 AND (c.scope_id=$3 OR (s.customer_id=$4 AND s.job_id IS NOT NULL AND (${archived})))
             ORDER BY c.created_at DESC,c.id DESC LIMIT 50 OFFSET $5`,
            [
              p.businessId,
              p.userId,
              scope.id,
              input.jobId ? null : scope.customer_id,
              offset,
            ],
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
              `SELECT c.*,CASE WHEN ${archived} THEN 1 ELSE 0 END AS historical
               FROM conversations c JOIN learning_scopes s ON s.business_id=c.business_id AND s.id=c.scope_id
               LEFT JOIN jobs j ON j.business_id=s.business_id AND j.id=s.job_id
               WHERE c.business_id=$1 AND c.owner_id=$2 AND c.id=$3`,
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
        if (input.removeMemories && p.role !== "owner") {
          fail(403, "Owner access required to remove learned memories");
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
