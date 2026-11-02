import { z } from "zod";
import type { Database } from "../../../packages/db/src/index";
import type { Principal } from "../../../packages/domain/src/index";
import {
  documentDate,
  documentSnapshot,
} from "../../../packages/domain/src/documents";
import { type Services, fail, id } from "./context";
import { canonical, digest } from "./providers";
import { assertDocumentJob, saveDocumentVersion } from "./document-drafts";
import {
  base64Bytes,
  bytesBase64,
  bytesHash,
  commercialRecord,
  documentOwner,
  documentPreference,
  loadCommercialDocument,
  loadDocumentProfile,
  lockDocuments,
  storedAsset,
} from "./document-records";
import { renderDocumentPdf, type DocumentPdfImages } from "./document-pdf";

export const approvalInput = z
  .object({
    version: z.number().int().positive(),
    contentHash: z.string().length(64),
  })
  .strict();
export const approvalEnvelope = z
  .object({
    document: documentSnapshot,
    documentId: z.string(),
    version: z.number().int(),
    number: z.string(),
    approvedAt: z.string(),
    approvedBy: z.string(),
    contentHash: z.string().length(64),
    recordHash: z.string().length(64),
  })
  .strict();
export const documentFile = z.object({
  version: z.number().int(),
  content_hash: z.string().length(64),
  pdf_hash: z.string().length(64),
  data_base64: z.string().max(1700000),
  payload: approvalEnvelope,
});
export async function pdfImages(
  tx: Database,
  p: Principal,
  snapshot: z.infer<typeof documentSnapshot>,
): Promise<DocumentPdfImages> {
  const load = async (
    assetId: string,
    purpose: "photo" | "logo",
    expectedHash?: string,
  ) => {
    const asset = storedAsset.parse(
      (
        await tx.query(
          "SELECT * FROM document_assets WHERE business_id=$1 AND id=$2",
          [p.businessId, assetId],
        )
      ).rows[0] ?? fail(404, "Document image not found"),
    );
    const bytes = base64Bytes(asset.data_base64);
    if (
      asset.purpose !== purpose ||
      (expectedHash && asset.content_hash !== expectedHash) ||
      (await bytesHash(bytes)) !== asset.content_hash
    ) {
      throw new Error("Document image fingerprint mismatch");
    }
    return bytes;
  };
  const photos = [];
  for (const photo of snapshot.photos) {
    photos.push({
      id: photo.id,
      bytes: await load(photo.id, "photo", photo.hash),
    });
  }
  return {
    logo: snapshot.template.spec.logoAssetId
      ? await load(snapshot.template.spec.logoAssetId, "logo")
      : null,
    photos,
  };
}
export async function approveCommercialDocument(
  s: Services,
  p: Principal,
  documentId: string,
  input: z.infer<typeof approvalInput>,
) {
  return s.scoped(p, async (tx) => {
    await lockDocuments(tx, p);
    await documentOwner(tx, p);
    const current = await loadCommercialDocument(tx, p, documentId, true),
      snapshot = current.payload;
    if (
      current.version !== input.version ||
      current.content_hash !== input.contentHash ||
      (await digest(canonical(snapshot))) !== input.contentHash
    ) {
      fail(
        409,
        "The document changed. Review its current version before approval",
      );
    }
    if (current.status === "approved") {
      return commercialRecord(tx, p, documentId);
    }
    if (snapshot.kind !== "credit_note") {
      await assertDocumentJob(s, tx, p, snapshot.context);
      const customer = (
        await tx.query(
          "SELECT version FROM customers WHERE business_id=$1 AND id=$2 FOR UPDATE",
          [p.businessId, current.customer_id],
        )
      ).rows[0];
      if (
        customer?.version !== snapshot.customer.version ||
        (await loadDocumentProfile(tx, p)).version !== snapshot.seller.version
      ) {
        fail(
          409,
          "Customer or business details changed. Save and review a fresh draft",
        );
      }
    } else {
      const original = await loadCommercialDocument(
        tx,
        p,
        current.source_invoice_id ?? fail(409, "Missing original invoice"),
        true,
      );
      if (
        original.status !== "approved" ||
        original.payload.kind !== "invoice" ||
        canonical(original.payload.lines) !== canonical(snapshot.lines) ||
        original.payload.total !== snapshot.total ||
        original.customer_id !== current.customer_id ||
        original.number !== snapshot.sourceNumber
      ) {
        fail(
          409,
          "The credit must retain the original invoice's exact customer and amounts",
        );
      }
      if (
        (
          await tx.query(
            "SELECT id FROM commercial_documents WHERE business_id=$1 AND source_invoice_id=$2 AND status='approved'",
            [p.businessId, original.id],
          )
        ).rows.length
      ) {
        fail(409, "This invoice already has an approved full credit note");
      }
    }
    if (
      !snapshot.seller.legalName ||
      !snapshot.seller.address ||
      snapshot.seller.vatStatus === "unconfigured" ||
      (snapshot.seller.vatStatus === "registered" && !snapshot.seller.vatNumber)
    ) {
      fail(
        409,
        "Add and confirm your business name, address and VAT details before approving",
      );
    }
    if (
      !snapshot.customer.address ||
      (snapshot.kind === "invoice" && !snapshot.supplyDate)
    ) {
      fail(
        400,
        "Add the customer billing address and invoice supply date before approving",
      );
    }
    if (!(await documentPreference(tx, p)).confirmed) {
      fail(
        409,
        "Preview and choose your business's default template before approving the first PDF",
      );
    }
    const sequence = z
      .number()
      .int()
      .positive()
      .parse(
        (
          await tx.query(
            "INSERT INTO commercial_document_counters(business_id,kind,next_number) VALUES($1,$2,1) ON CONFLICT(business_id,kind) DO UPDATE SET next_number=commercial_document_counters.next_number+1 RETURNING next_number",
            [p.businessId, snapshot.kind],
          )
        ).rows[0]?.next_number,
      );
    const prefix = {
      estimate: "EST",
      quote: "QUO",
      invoice: "INV",
      credit_note: "CRN",
    }[snapshot.kind];
    const number = "M-" + prefix + "-" + String(sequence).padStart(6, "0"),
      approvedAt = new Date().toISOString();
    const envelope = {
      document: snapshot,
      documentId,
      version: current.version,
      number,
      approvedAt,
      approvedBy: p.userId,
      contentHash: input.contentHash,
    };
    const recordHash = await digest(canonical(envelope));
    const pdf = await renderDocumentPdf(
      snapshot,
      { documentId, version: current.version, number, approvedAt, recordHash },
      await pdfImages(tx, p, snapshot),
    );
    const pdfHash = await bytesHash(pdf);
    await tx.query(
      "INSERT INTO commercial_document_files(business_id,document_id,version,content_hash,pdf_hash,payload,data_base64) VALUES($1,$2,$3,$4,$5,$6,$7)",
      [
        p.businessId,
        documentId,
        current.version,
        input.contentHash,
        pdfHash,
        JSON.stringify({ ...envelope, recordHash }),
        bytesBase64(pdf),
      ],
    );
    await tx.query(
      "UPDATE commercial_documents SET status='approved',number=$1,approved_at=$2,approved_by=$3 WHERE business_id=$4 AND id=$5 AND status='draft'",
      [number, approvedAt, p.userId, p.businessId, documentId],
    );
    await s.audit(tx, p, "document.approved", documentId, {
      version: current.version,
      contentHash: input.contentHash,
      recordHash,
      pdfHash,
      number,
    });
    return commercialRecord(tx, p, documentId);
  });
}
export const creditInput = z
  .object({
    operation: z.uuid(),
    issueDate: documentDate,
    reason: z.string().trim().min(1).max(1000),
  })
  .strict();
export async function creditCommercialInvoice(
  s: Services,
  p: Principal,
  invoiceId: string,
  input: z.infer<typeof creditInput>,
) {
  return s.scoped(p, async (tx) => {
    await lockDocuments(tx, p);
    await documentOwner(tx, p);
    const inputHash = await digest(canonical({ invoiceId, ...input }));
    const replay = (
      await tx.query(
        "SELECT document_id,input_hash,created_by FROM commercial_document_versions WHERE business_id=$1 AND operation_id=$2",
        [p.businessId, input.operation],
      )
    ).rows[0];
    if (replay) {
      if (replay.input_hash !== inputHash || replay.created_by !== p.userId) {
        fail(409, "Credit operation belongs to different details");
      }
      return commercialRecord(tx, p, z.string().parse(replay.document_id));
    }
    const invoice = await loadCommercialDocument(tx, p, invoiceId, true);
    if (invoice.status !== "approved" || invoice.payload.kind !== "invoice") {
      fail(409, "Choose an approved invoice to credit");
    }
    if (
      (
        await tx.query(
          "SELECT id FROM commercial_documents WHERE business_id=$1 AND source_invoice_id=$2 AND status='approved'",
          [p.businessId, invoiceId],
        )
      ).rows.length
    ) {
      fail(409, "This invoice already has an approved full credit note");
    }
    const snapshot = documentSnapshot.parse({
      ...invoice.payload,
      kind: "credit_note",
      issueDate: input.issueDate,
      dueDate: null,
      notes: input.reason,
      workDescription: "Full credit of " + invoice.number,
      photos: [],
      sourceDocumentId: invoice.id,
      sourceNumber: invoice.number,
    });
    const documentId = id(),
      hash = await digest(canonical(snapshot));
    await tx.query(
      "INSERT INTO commercial_documents(id,business_id,job_id,customer_id,context_version,kind,version,payload,content_hash,net,tax,total,currency,customer_name,job_title,source_invoice_id,created_by) VALUES($1,$2,$3,$4,$5,'credit_note',1,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15)",
      [
        documentId,
        p.businessId,
        invoice.job_id,
        invoice.customer_id,
        invoice.context_version,
        JSON.stringify(snapshot),
        hash,
        snapshot.net,
        snapshot.tax,
        snapshot.total,
        snapshot.currency,
        snapshot.customer.name,
        snapshot.jobTitle,
        invoiceId,
        p.userId,
      ],
    );
    await saveDocumentVersion(
      s,
      tx,
      p,
      documentId,
      1,
      snapshot,
      input.operation,
      inputHash,
    );
    return commercialRecord(tx, p, documentId);
  });
}
