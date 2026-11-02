import { type Services, fail } from "./context";
export function registerRecords(services: Services) {
  const { app, scoped, office } = services;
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
          "customers",
          "learning_scopes",
          "learning_settings",
          "conversations",
          "conversation_items",
          "learning_sources",
          "learning_evidence",
          "learning_jobs",
          "learning_usage",
          "memory_suppressions",
          "generated_drafts",
          "document_profiles",
          "document_template_preferences",
          "document_template_versions",
          "commercial_documents",
          "commercial_document_versions",
          "document_photo_references",
          "document_logo_references",
        ]) {
          result[table] = (
            await tx.query(`SELECT * FROM ${table} WHERE business_id=$1`, [
              p.businessId,
            ])
          ).rows;
        }
        result.document_files = (
          await tx.query(
            "SELECT document_id,version,content_hash,pdf_hash,payload,created_at FROM commercial_document_files WHERE business_id=$1",
            [p.businessId],
          )
        ).rows;
        result.document_assets = (
          await tx.query(
            "SELECT id,job_id,customer_id,context_version,purpose,width,height,content_hash,created_by,created_at FROM document_assets WHERE business_id=$1",
            [p.businessId],
          )
        ).rows;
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
