import { z } from "zod";
import {
  learningContext,
  memoryInput,
  reviewInput,
} from "../../../packages/domain/src/learning";
import { type Services, fail, id } from "./context";
import { resolveScope } from "./learning-context";
import { learningSettings } from "./learning-sources";
import { digest } from "./providers";
import { forgetMemories, forgetMemoriesInput } from "./forget-memories";

export function registerLearning(s: Services) {
  const { app, scoped, audit, env } = s;
  app.use("/api/learning/*", async (c, next) => {
    if (c.get("principal").role !== "owner") {
      fail(403, "Owner access required");
    }
    return next();
  });
  app.post("/api/learning/forget", async (c) => {
    return c.json(
      await forgetMemories(
        s,
        c.get("principal"),
        forgetMemoriesInput.parse(await c.req.json()),
      ),
    );
  });
  app.get("/api/learning/settings", async (c) => {
    const p = c.get("principal");
    return c.json(
      await scoped(p, async (tx) => {
        const settings = await learningSettings(tx, p.businessId);
        const month = new Date().toISOString().slice(0, 7);
        const used =
          (
            await tx.query(
              "SELECT count(*)::integer AS count FROM learning_usage WHERE business_id=$1 AND month=$2",
              [p.businessId, month],
            )
          ).rows[0]?.count ?? 0;
        return {
          ...settings,
          available: env.ENABLE_LEARNING === "true" && !!env.OPENAI_API_KEY,
          mode: env.LEARNING_MODE === "automatic" ? "automatic" : "review",
          used,
          cap: Number(env.LEARNING_TASK_CAP || 100),
        };
      }),
    );
  });
  app.patch("/api/learning/settings", async (c) => {
    const p = c.get("principal");
    const input = z
      .object({ enabled: z.boolean(), generation: z.number().int().positive() })
      .strict()
      .parse(await c.req.json());
    return c.json(
      await scoped(p, async (tx) => {
        await learningSettings(tx, p.businessId);
        const result = await tx.query(
          "UPDATE learning_settings SET enabled=$1,generation=generation+1 WHERE business_id=$2 AND generation=$3 RETURNING enabled,generation",
          [input.enabled ? 1 : 0, p.businessId, input.generation],
        );
        if (!result.rows.length) {
          fail(409, "Learning settings changed. Refresh before editing.");
        }
        // Pausing invalidates every outstanding activation, including in-flight results.
        await tx.query(
          "UPDATE learning_jobs SET state='cancelled' WHERE business_id=$1 AND state IN ('pending','running')",
          [p.businessId],
        );
        await audit(tx, p, "learning.settings_changed", p.businessId);
        return result.rows[0];
      }),
    );
  });
  app.get("/api/learning/memories", async (c) => {
    const p = c.get("principal");
    const input = learningContext.parse({
      ...(c.req.query("customerId")
        ? { customerId: c.req.query("customerId") }
        : {}),
      ...(c.req.query("jobId") ? { jobId: c.req.query("jobId") } : {}),
      ...(c.req.query("contextVersion")
        ? { contextVersion: Number(c.req.query("contextVersion")) }
        : {}),
    });
    return c.json(
      await scoped(p, async (tx) => {
        const scope = await resolveScope(tx, p, input);
        return {
          scope,
          memories: (
            await tx.query(
              "SELECT id,kind,body,source,scope_id,status,category,value,version,evidence_count,created_at FROM memories WHERE business_id=$1 AND scope_id=$2 AND status NOT IN ('forgotten','superseded') ORDER BY created_at DESC LIMIT 200",
              [p.businessId, scope.id],
            )
          ).rows,
        };
      }),
    );
  });
  app.post("/api/memories", async (c) => {
    const p = c.get("principal");
    if (p.role !== "owner") {
      fail(403, "Owner access required");
    }
    const input = memoryInput.parse(await c.req.json());
    return c.json(
      await scoped(p, async (tx) => {
        const scope = await resolveScope(tx, p, input.context);
        const memoryId = id();
        const result = await tx.query(
          "INSERT INTO memories(id,business_id,kind,body,source,confirmed_by,scope_id) VALUES($1,$2,$3,$4,'owner_instruction',$5,$6) RETURNING *",
          [memoryId, p.businessId, input.kind, input.body, p.userId, scope.id],
        );
        await audit(tx, p, "memory.confirmed", memoryId);
        return result.rows[0];
      }),
      201,
    );
  });
  app.patch("/api/learning/memories/:id", async (c) => {
    const p = c.get("principal");
    const input = reviewInput.parse(await c.req.json());
    return c.json(
      await scoped(p, async (tx) => {
        const m = z
          .object({
            id: z.string(),
            scope_id: z.string(),
            category: z.string(),
            value: z.string(),
            version: z.number(),
            status: z.string(),
          })
          .parse(
            (
              await tx.query(
                "SELECT * FROM memories WHERE business_id=$1 AND id=$2 FOR UPDATE",
                [p.businessId, c.req.param("id")],
              )
            ).rows[0] ?? fail(404, "Memory not found"),
          );
        if (
          m.version !== input.version ||
          ["forgotten", "superseded"].includes(m.status)
        ) {
          fail(409, "The memory changed. Refresh before reviewing.");
        }
        if (input.action === "reject") {
          await tx.query(
            "INSERT INTO memory_suppressions(business_id,scope_id,category,value) VALUES($1,$2,$3,$4) ON CONFLICT DO NOTHING",
            [p.businessId, m.scope_id, m.category, await digest(m.value)],
          );
          await tx.query(
            "UPDATE memories SET status='forgotten',body='',value='',version=version+1 WHERE business_id=$1 AND id=$2",
            [p.businessId, m.id],
          );
          await tx.query(
            "DELETE FROM learning_evidence WHERE business_id=$1 AND memory_id=$2",
            [p.businessId, m.id],
          );
        } else {
          if (input.action === "edit" && !input.body) {
            fail(400, "Enter the corrected memory");
          }
          if (m.category !== "other") {
            await tx.query(
              "UPDATE memories SET status='superseded',version=version+1 WHERE business_id=$1 AND scope_id=$2 AND category=$3 AND id<>$4 AND status IN ('confirmed','learned')",
              [p.businessId, m.scope_id, m.category, m.id],
            );
          }
          await tx.query(
            "UPDATE memories SET status='confirmed',confirmed_by=$1,source='owner_instruction',body=coalesce($2,body),category=CASE WHEN $2 IS NULL THEN category ELSE 'other' END,value=CASE WHEN $2 IS NULL THEN value ELSE '' END,version=version+1 WHERE business_id=$3 AND id=$4",
            [p.userId, input.body ?? null, p.businessId, m.id],
          );
        }
        await audit(tx, p, "memory.reviewed", m.id, {
          previousVersion: m.version,
          version: m.version + 1,
          action: input.action,
        });
        return { ok: true };
      }),
    );
  });
  app.delete("/api/memories/:id", async (c) => {
    const p = c.get("principal");
    if (p.role !== "owner") {
      fail(403, "Owner access required");
    }
    return c.json(
      await scoped(p, async (tx) => {
        const m = (
          await tx.query(
            "SELECT scope_id,category,value FROM memories WHERE business_id=$1 AND id=$2",
            [p.businessId, c.req.param("id")],
          )
        ).rows[0];
        if (m) {
          const memory = z
            .object({
              scope_id: z.string(),
              category: z.string(),
              value: z.string(),
            })
            .parse(m);
          await tx.query(
            "INSERT INTO memory_suppressions(business_id,scope_id,category,value) VALUES($1,$2,$3,$4) ON CONFLICT DO NOTHING",
            [
              p.businessId,
              memory.scope_id,
              memory.category,
              await digest(memory.value),
            ],
          );
          await tx.query(
            "DELETE FROM memories WHERE business_id=$1 AND id=$2",
            [p.businessId, c.req.param("id")],
          );
        }
        await audit(tx, p, "memory.forgotten", c.req.param("id"));
        return { ok: true };
      }),
    );
  });
  app.get("/api/learning/memories/:id/sources", async (c) => {
    const p = c.get("principal");
    return c.json(
      await scoped(
        p,
        async (tx) =>
          (
            await tx.query(
              "SELECT s.id,s.source_key,s.group_key,s.body,s.conversation_id,s.created_at FROM learning_sources s JOIN learning_evidence e ON e.source_id=s.id AND e.business_id=s.business_id WHERE s.business_id=$1 AND e.memory_id=$2 ORDER BY s.created_at DESC LIMIT 50",
              [p.businessId, c.req.param("id")],
            )
          ).rows,
      ),
    );
  });
}
