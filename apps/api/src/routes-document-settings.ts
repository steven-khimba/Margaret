import { z } from "zod";
import { documentProfile } from "../../../packages/domain/src/documents";
import type { Services } from "./context";
import {
  documentPreference,
  documentTemplate,
  loadDocumentProfile,
} from "./document-records";
import {
  activateTemplate,
  customizationInput,
  proposeTemplate,
  saveDocumentProfile,
} from "./document-settings";
import { templatePreview } from "./document-previews";

export function registerDocumentSettings(s: Services) {
  const { app, scoped, office } = s;
  app.get("/api/document-profile", async (c) => {
    const p = c.get("principal");
    office(p);
    return c.json(await scoped(p, (tx) => loadDocumentProfile(tx, p)));
  });
  app.put("/api/document-profile", async (c) => {
    const p = c.get("principal");
    office(p);
    return c.json(
      await saveDocumentProfile(
        s,
        p,
        documentProfile.parse(await c.req.json()),
      ),
    );
  });
  app.get("/api/document-templates", async (c) => {
    const p = c.get("principal");
    office(p);
    return c.json(
      await scoped(p, async (tx) => {
        const versions = (
          await tx.query(
            "SELECT id,version,parent_id,content_hash,created_by,created_at FROM document_template_versions WHERE business_id=$1 ORDER BY version DESC LIMIT 100",
            [p.businessId],
          )
        ).rows;
        return { preference: await documentPreference(tx, p), versions };
      }),
    );
  });
  app.post("/api/document-templates", async (c) => {
    const p = c.get("principal");
    office(p);
    return c.json(
      await proposeTemplate(s, p, customizationInput.parse(await c.req.json())),
      201,
    );
  });
  app.get("/api/document-templates/:id", async (c) => {
    const p = c.get("principal");
    office(p);
    return c.json(
      await scoped(p, (tx) => documentTemplate(tx, p, c.req.param("id"))),
    );
  });
  app.post("/api/document-templates/:id/activate", async (c) => {
    const p = c.get("principal");
    office(p);
    const input = z
      .object({ preferenceVersion: z.number().int().nonnegative() })
      .strict()
      .parse(await c.req.json());
    return c.json(
      await activateTemplate(s, p, c.req.param("id"), input.preferenceVersion),
    );
  });
  app.get("/api/document-templates/:id/preview", async (c) => {
    const p = c.get("principal");
    office(p);
    const query = z
      .object({ documentId: z.string().min(1).max(200).optional() })
      .strict()
      .parse(c.req.query());
    const pdf = await templatePreview(
      s,
      p,
      c.req.param("id"),
      query.documentId,
    );
    return c.body(new Uint8Array(pdf), 200, {
      "Content-Type": "application/pdf",
      "Content-Disposition": 'inline; filename="template-preview.pdf"',
      "Cache-Control": "no-store",
    });
  });
}
