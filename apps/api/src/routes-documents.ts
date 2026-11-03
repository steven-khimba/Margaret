import { z } from "zod";
import { documentWrite } from "../../../packages/domain/src/documents";
import type { Services } from "./context";
import { fail } from "./context";
import {
  commercialRecord,
  loadCommercialDocument,
  bytesHash,
  base64Bytes,
} from "./document-records";
import {
  createCommercialDraft,
  editCommercialDraft,
  documentEdit,
} from "./document-drafts";
import {
  approveCommercialDocument,
  approvalInput,
  creditCommercialInvoice,
  creditInput,
  documentFile,
  pdfImages,
} from "./document-approval";
import { renderDocumentPdf } from "./document-pdf";
import { canonical, digest } from "./providers";

const summary = z.object({
  id: z.string(),
  kind: z.string(),
  status: z.string(),
  version: z.number().int(),
  number: z.string().nullable(),
  customer_name: z.string(),
  job_title: z.string(),
  total: z.number().int().safe(),
  currency: z.string(),
  created_at: z
    .union([z.string(), z.date()])
    .transform((v) => (v instanceof Date ? v.toISOString() : v)),
});
export function registerDocuments(s: Services) {
  const { app, scoped, office } = s;
  app.get("/api/documents", async (c) => {
    const p = c.get("principal");
    office(p);
    const query = z
      .object({
        jobId: z.string().optional(),
        customerId: z.string().optional(),
        contextVersion: z.coerce.number().int().positive().optional(),
        cursor: z.uuid().optional(),
      })
      .strict()
      .parse(c.req.query());
    return c.json(
      await scoped(p, async (tx) => {
        const params: unknown[] = [p.businessId];
        let filter = "";
        if (query.jobId) {
          const job = await s.job(tx, p, query.jobId);
          if (
            job.customer_id !== query.customerId ||
            job.context_version !== query.contextVersion
          ) {
            fail(
              409,
              "The job's customer changed. Reopen it before viewing documents",
            );
          }
          params.push(query.jobId, query.customerId, query.contextVersion);
          filter += " AND job_id=$2 AND customer_id=$3 AND context_version=$4";
        } else if (query.customerId || query.contextVersion) {
          fail(400, "Choose a job with its exact customer context");
        }
        if (query.cursor) {
          params.push(query.cursor);
          const placeholder = "$" + params.length;
          if (
            !(
              await tx.query(
                "SELECT id FROM commercial_documents WHERE business_id=$1 AND id=$2",
                [p.businessId, query.cursor],
              )
            ).rows.length
          ) {
            fail(404, "Document cursor not found");
          }
          filter += ` AND (created_at<(SELECT created_at FROM commercial_documents WHERE business_id=$1 AND id=${placeholder}) OR (created_at=(SELECT created_at FROM commercial_documents WHERE business_id=$1 AND id=${placeholder}) AND id<${placeholder}))`;
        }
        const rows = z
          .array(summary)
          .parse(
            (
              await tx.query(
                "SELECT id,kind,status,version,number,customer_name,job_title,total,currency,created_at FROM commercial_documents WHERE business_id=$1" +
                  filter +
                  " ORDER BY created_at DESC,id DESC LIMIT 50",
                params,
              )
            ).rows,
          );
        return {
          documents: rows,
          nextCursor: rows.length === 50 ? (rows.at(-1)?.id ?? null) : null,
        };
      }),
    );
  });
  app.post("/api/documents", async (c) => {
    const p = c.get("principal");
    office(p);
    return c.json(
      await createCommercialDraft(
        s,
        p,
        documentWrite.parse(await c.req.json()),
      ),
      201,
    );
  });
  app.get("/api/documents/:id", async (c) => {
    const p = c.get("principal");
    office(p);
    return c.json(
      await scoped(p, (tx) => commercialRecord(tx, p, c.req.param("id"))),
    );
  });
  app.patch("/api/documents/:id", async (c) => {
    const p = c.get("principal");
    office(p);
    return c.json(
      await editCommercialDraft(
        s,
        p,
        c.req.param("id"),
        documentEdit.parse(await c.req.json()),
      ),
    );
  });
  app.post("/api/documents/:id/approve", async (c) => {
    const p = c.get("principal");
    office(p);
    return c.json(
      await approveCommercialDocument(
        s,
        p,
        c.req.param("id"),
        approvalInput.parse(await c.req.json()),
      ),
    );
  });
  app.post("/api/documents/:id/credit", async (c) => {
    const p = c.get("principal");
    office(p);
    return c.json(
      await creditCommercialInvoice(
        s,
        p,
        c.req.param("id"),
        creditInput.parse(await c.req.json()),
      ),
      201,
    );
  });
  app.get("/api/documents/:id/history", async (c) => {
    const p = c.get("principal");
    office(p);
    return c.json(
      await scoped(p, async (tx) => {
        await loadCommercialDocument(tx, p, c.req.param("id"));
        return (
          await tx.query(
            "SELECT version,content_hash,created_by,created_at FROM commercial_document_versions WHERE business_id=$1 AND document_id=$2 ORDER BY version DESC LIMIT 100",
            [p.businessId, c.req.param("id")],
          )
        ).rows;
      }),
    );
  });
  app.get("/api/documents/:id/pdf", async (c) => {
    const p = c.get("principal");
    office(p);
    const version = z.coerce
      .number()
      .int()
      .positive()
      .optional()
      .parse(c.req.query("version"));
    const result = await scoped(p, async (tx) => {
      const doc = await loadCommercialDocument(tx, p, c.req.param("id"));
      if (version !== undefined && doc.version !== version) {
        fail(
          409,
          "This document changed. Reload its current version before reviewing it.",
        );
      }
      if (doc.status === "draft") {
        return {
          bytes: await renderDocumentPdf(
            doc.payload,
            {
              documentId: doc.id,
              version: doc.version,
              number: null,
              approvedAt: null,
              recordHash: doc.content_hash,
            },
            await pdfImages(tx, p, doc.payload),
          ),
          filename: "draft-preview.pdf",
          hash: null,
        };
      }
      const file = documentFile.parse(
        (
          await tx.query(
            "SELECT * FROM commercial_document_files WHERE business_id=$1 AND document_id=$2",
            [p.businessId, doc.id],
          )
        ).rows[0],
      );
      const bytes = base64Bytes(file.data_base64),
        { recordHash, ...envelope } = file.payload;
      if (
        file.version !== doc.version ||
        file.content_hash !== doc.content_hash ||
        (await bytesHash(bytes)) !== file.pdf_hash ||
        (await digest(canonical(envelope))) !== recordHash
      ) {
        throw new Error("Approved PDF fingerprint mismatch");
      }
      await s.audit(tx, p, "document.pdf.opened", doc.id, {
        pdfHash: file.pdf_hash,
        version: doc.version,
      });
      return {
        bytes,
        filename: (doc.number ?? doc.id) + ".pdf",
        hash: file.pdf_hash,
      };
    });
    c.header("Content-Type", "application/pdf");
    c.header("Content-Disposition", `inline; filename="${result.filename}"`);
    c.header("Cache-Control", "no-store");
    if (result.hash) {
      c.header("X-Document-SHA256", result.hash);
    }
    return c.body(new Uint8Array(result.bytes));
  });
}
