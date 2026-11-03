import { resolveDocumentAttachments } from "./document-attachments";
import { z } from "zod";
import type { Database } from "../../../packages/db/src/index";
import type { Principal } from "../../../packages/domain/src/index";
import {
  documentSnapshot,
  documentWrite,
  calculateDocumentLines,
} from "../../../packages/domain/src/documents";
import { type Services, fail, id } from "./context";
import { canonical, digest } from "./providers";
import {
  commercialRecord,
  documentTemplate,
  loadCommercialDocument,
  loadDocumentProfile,
  lockDocuments,
  storedAsset,
} from "./document-records";

export async function assertDocumentJob(
  s: Services,
  tx: Database,
  p: Principal,
  context: z.infer<typeof documentSnapshot>["context"],
) {
  const job = await s.job(tx, p, context.jobId, { lock: true });
  if (
    job.customer_id !== context.customerId ||
    job.context_version !== context.contextVersion ||
    job.version !== context.jobVersion
  ) {
    fail(
      409,
      "The job or customer changed. Reopen the job before preparing this document",
    );
  }
  return job;
}
export async function snapshotDocument(
  s: Services,
  tx: Database,
  p: Principal,
  input: z.infer<typeof documentWrite>,
) {
  const job = await assertDocumentJob(s, tx, p, input.context);
  if (
    input.kind !== "invoice" &&
    ["accepted", "in_progress", "completed", "cancelled"].includes(job.status)
  ) {
    fail(
      409,
      "Additional quoted work needs a separate job after customer acceptance",
    );
  }
  const profile = await loadDocumentProfile(tx, p);
  if (profile.version !== input.profileVersion) {
    fail(409, "Business details changed. Reload before preparing the document");
  }
  if (
    profile.vatStatus !== "registered" &&
    input.lines.some((line) => (line.taxBps ?? 0) > 0)
  ) {
    fail(400, "Only VAT-registered businesses can charge VAT");
  }
  const customer = z
    .object({ id: z.string(), name: z.string(), version: z.number().int() })
    .parse(
      (
        await tx.query(
          "SELECT id,name,version FROM customers WHERE business_id=$1 AND id=$2 FOR UPDATE",
          [p.businessId, input.context.customerId],
        )
      ).rows[0],
    );
  const business = z
    .object({ currency: z.enum(["EUR", "GBP"]), country: z.enum(["IE", "GB"]) })
    .parse(
      (
        await tx.query("SELECT currency,country FROM businesses WHERE id=$1", [
          p.businessId,
        ])
      ).rows[0],
    );
  const photos = [];
  for (const photo of input.photos) {
    const asset = storedAsset.parse(
      (
        await tx.query(
          "SELECT * FROM document_assets WHERE business_id=$1 AND id=$2",
          [p.businessId, photo.id],
        )
      ).rows[0] ?? fail(404, "Photo not found"),
    );
    if (
      asset.purpose !== "photo" ||
      asset.job_id !== job.id ||
      asset.customer_id !== customer.id ||
      asset.context_version !== input.context.contextVersion
    ) {
      fail(409, "A photo belongs to a different job or customer");
    }
    photos.push({
      id: asset.id,
      hash: asset.content_hash,
      width: asset.width,
      height: asset.height,
      caption: photo.caption,
    });
  }
  let sourceNumber: string | null = null;
  if (input.sourceDocumentId) {
    const source = await loadCommercialDocument(tx, p, input.sourceDocumentId);
    if (
      source.status !== "approved" ||
      source.customer_id !== customer.id ||
      source.job_id !== job.id ||
      source.payload.kind === "credit_note"
    ) {
      fail(409, "Choose an approved document for this exact customer and job");
    }
    if (
      source.payload.kind === "invoice" &&
      !(
        await tx.query(
          "SELECT id FROM commercial_documents WHERE business_id=$1 AND source_invoice_id=$2 AND status='approved'",
          [p.businessId, source.id],
        )
      ).rows.length
    ) {
      fail(409, "Approve a full credit note before replacing an invoice");
    }
    sourceNumber = source.number;
  }
  return documentSnapshot.parse({
    kind: input.kind,
    context: input.context,
    seller: profile,
    customer: {
      ...customer,
      address: input.billToAddress,
      vatNumber: input.customerVatNumber,
    },
    jobTitle: job.title,
    jobSite: job.site,
    ...business,
    issueDate: input.issueDate,
    supplyDate: input.supplyDate,
    dueDate: input.dueDate,
    workDescription: input.workDescription,
    notes: input.notes,
    photos,
    ...(input.attachments?.length
      ? {
          attachments: await resolveDocumentAttachments(
            tx,
            p,
            input.context,
            input.attachments,
          ),
        }
      : {}),
    template: await documentTemplate(tx, p, input.templateId),
    ...calculateDocumentLines(input.lines, profile.defaultTaxBps),
    sourceDocumentId: input.sourceDocumentId,
    sourceNumber,
  });
}
export async function saveDocumentVersion(
  s: Services,
  tx: Database,
  p: Principal,
  documentId: string,
  version: number,
  snapshot: z.infer<typeof documentSnapshot>,
  operation: string,
  inputHash: string,
) {
  const hash = await digest(canonical(snapshot));
  await tx.query(
    "INSERT INTO commercial_document_versions(business_id,document_id,version,payload,content_hash,operation_id,input_hash,created_by) VALUES($1,$2,$3,$4,$5,$6,$7,$8)",
    [
      p.businessId,
      documentId,
      version,
      JSON.stringify(snapshot),
      hash,
      operation,
      inputHash,
      p.userId,
    ],
  );
  for (const photo of snapshot.photos) {
    await tx.query(
      "INSERT INTO document_photo_references(business_id,document_id,version,asset_id) VALUES($1,$2,$3,$4)",
      [p.businessId, documentId, version, photo.id],
    );
  }
  await s.audit(tx, p, "document.draft.saved", documentId, { version, hash });
  return hash;
}
async function replayDocument(
  tx: Database,
  p: Principal,
  operation: string,
  inputHash: string,
  documentId?: string,
) {
  const existing = (
    await tx.query(
      "SELECT document_id,input_hash,created_by FROM commercial_document_versions WHERE business_id=$1 AND operation_id=$2",
      [p.businessId, operation],
    )
  ).rows[0];
  if (!existing) {
    return null;
  }
  if (
    existing.input_hash !== inputHash ||
    existing.created_by !== p.userId ||
    (documentId && existing.document_id !== documentId)
  ) {
    fail(409, "Document operation already belongs to different details");
  }
  return commercialRecord(tx, p, z.string().parse(existing.document_id));
}
export async function createCommercialDraft(
  s: Services,
  p: Principal,
  input: z.infer<typeof documentWrite>,
) {
  return s.scoped(p, async (tx) => {
    await lockDocuments(tx, p);
    const inputHash = await digest(canonical(input)),
      replay = await replayDocument(tx, p, input.operation, inputHash);
    if (replay) {
      return replay;
    }
    const snapshot = await snapshotDocument(s, tx, p, input),
      documentId = id(),
      hash = await digest(canonical(snapshot));
    await tx.query(
      "INSERT INTO commercial_documents(id,business_id,job_id,customer_id,context_version,kind,version,payload,content_hash,net,tax,total,currency,customer_name,job_title,created_by) VALUES($1,$2,$3,$4,$5,$6,1,$7,$8,$9,$10,$11,$12,$13,$14,$15)",
      [
        documentId,
        p.businessId,
        input.context.jobId,
        input.context.customerId,
        input.context.contextVersion,
        input.kind,
        JSON.stringify(snapshot),
        hash,
        snapshot.net,
        snapshot.tax,
        snapshot.total,
        snapshot.currency,
        snapshot.customer.name,
        snapshot.jobTitle,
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
export const documentEdit = z
  .object({
    version: z.number().int().positive(),
    contentHash: z.string().length(64),
    input: documentWrite,
  })
  .strict();
export async function editCommercialDraft(
  s: Services,
  p: Principal,
  documentId: string,
  edit: z.infer<typeof documentEdit>,
) {
  return s.scoped(p, async (tx) => {
    await lockDocuments(tx, p);
    const inputHash = await digest(canonical(edit)),
      replay = await replayDocument(
        tx,
        p,
        edit.input.operation,
        inputHash,
        documentId,
      );
    if (replay) {
      return replay;
    }
    const current = await loadCommercialDocument(tx, p, documentId, true);
    if (
      current.status !== "draft" ||
      current.version !== edit.version ||
      current.content_hash !== edit.contentHash
    ) {
      fail(409, "This document changed or was approved. Reload before editing");
    }
    if (current.payload.kind === "credit_note") {
      fail(409, "Credit notes retain the original invoice's exact amounts");
    }
    if (
      current.job_id !== edit.input.context.jobId ||
      current.customer_id !== edit.input.context.customerId ||
      current.context_version !== edit.input.context.contextVersion ||
      current.payload.kind !== edit.input.kind
    ) {
      fail(
        409,
        "A document cannot be reassigned to another job, customer or kind",
      );
    }
    const snapshot = await snapshotDocument(s, tx, p, edit.input),
      hash = await digest(canonical(snapshot));
    await tx.query(
      "UPDATE commercial_documents SET version=$1,payload=$2,content_hash=$3,net=$4,tax=$5,total=$6,customer_name=$7,job_title=$8 WHERE business_id=$9 AND id=$10 AND status='draft'",
      [
        current.version + 1,
        JSON.stringify(snapshot),
        hash,
        snapshot.net,
        snapshot.tax,
        snapshot.total,
        snapshot.customer.name,
        snapshot.jobTitle,
        p.businessId,
        documentId,
      ],
    );
    await saveDocumentVersion(
      s,
      tx,
      p,
      documentId,
      current.version + 1,
      snapshot,
      edit.input.operation,
      inputHash,
    );
    return commercialRecord(tx, p, documentId);
  });
}
