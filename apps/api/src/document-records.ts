import { z } from "zod";
import type { Database } from "../../../packages/db/src/index";
import type { Principal } from "../../../packages/domain/src/index";
import { canApprove } from "../../../packages/domain/src/index";
import {
  documentProfile,
  documentSnapshot,
  commercialDocument,
} from "../../../packages/domain/src/documents";
import {
  defaultTemplate,
  templateSpec,
  templateSnapshot,
  templatePreference,
} from "../../../packages/domain/src/document-templates";
import { canonical, digest } from "./providers";
import { fail } from "./http-error";

const timestamp = z
  .union([z.string(), z.date()])
  .transform((v) => (v instanceof Date ? v.toISOString() : v));
export const storedDocument = z.object({
  id: z.string(),
  business_id: z.string(),
  job_id: z.string(),
  customer_id: z.string(),
  context_version: z.number().int(),
  version: z.number().int(),
  status: z.enum(["draft", "approved"]),
  payload: documentSnapshot,
  content_hash: z.string().length(64),
  number: z.string().nullable(),
  approved_at: timestamp.nullable(),
  approved_by: z.string().nullable(),
  source_invoice_id: z.string().nullable(),
  created_at: timestamp,
});
export const storedAsset = z.object({
  id: z.string(),
  purpose: z.enum(["photo", "logo"]),
  job_id: z.string().nullable(),
  customer_id: z.string().nullable(),
  context_version: z.number().int().nullable(),
  width: z.number().int().positive(),
  height: z.number().int().positive(),
  content_hash: z.string().length(64),
  data_base64: z.string().max(300000),
  created_by: z.string(),
  operation_id: z.string(),
  input_hash: z.string(),
});
export async function documentOwner(tx: Database, p: Principal) {
  if (
    !canApprove(p.role) ||
    !(
      await tx.query(
        "SELECT 1 FROM memberships WHERE business_id=$1 AND user_id=$2 AND role='owner'",
        [p.businessId, p.userId],
      )
    ).rows.length
  ) {
    fail(403, "The business owner must approve this change");
  }
}
export async function lockDocuments(tx: Database, p: Principal) {
  await tx.query("SELECT id FROM businesses WHERE id=$1 FOR UPDATE", [
    p.businessId,
  ]);
}
export async function loadDocumentProfile(tx: Database, p: Principal) {
  const row = (
    await tx.query(
      "SELECT version,payload FROM document_profiles WHERE business_id=$1",
      [p.businessId],
    )
  ).rows[0];
  if (row) {
    const profile = documentProfile.parse(row.payload);
    if (profile.version !== row.version) {
      throw new Error("Document profile version mismatch");
    }
    return profile;
  }
  const business = (
    await tx.query("SELECT name FROM businesses WHERE id=$1", [p.businessId])
  ).rows[0];
  return documentProfile.parse({
    version: 0,
    legalName: z.string().parse(business?.name),
    address: "",
    contact: "",
    vatStatus: "unconfigured",
    vatNumber: "",
    defaultTaxBps: 0,
    paymentDetails: "",
  });
}
export async function documentTemplate(
  tx: Database,
  p: Principal,
  id: string | null = null,
) {
  const pref = (
    await tx.query(
      "SELECT version,template_id,confirmed FROM document_template_preferences WHERE business_id=$1",
      [p.businessId],
    )
  ).rows[0];
  const selected =
    id ?? (pref ? z.string().nullable().parse(pref.template_id) : null);
  if (!selected || selected === "margaret-standard-v1") {
    return templateSnapshot.parse({
      id: "margaret-standard-v1",
      version: 0,
      baseId: "margaret-standard-v1",
      customized: false,
      hash: await digest(canonical(defaultTemplate)),
      spec: defaultTemplate,
    });
  }
  const row =
    (
      await tx.query(
        "SELECT * FROM document_template_versions WHERE business_id=$1 AND id=$2",
        [p.businessId, selected],
      )
    ).rows[0] ?? fail(404, "Template not found");
  const spec = templateSpec.parse(row.payload);
  if ((await digest(canonical(spec))) !== row.content_hash) {
    throw new Error("Template fingerprint mismatch");
  }
  return templateSnapshot.parse({
    id: row.id,
    version: row.version,
    baseId: row.base_id,
    customized: row.customized === 1,
    hash: row.content_hash,
    spec,
  });
}
export async function documentPreference(tx: Database, p: Principal) {
  const pref = (
    await tx.query(
      "SELECT version,confirmed FROM document_template_preferences WHERE business_id=$1",
      [p.businessId],
    )
  ).rows[0];
  return templatePreference.parse({
    version: pref?.version ?? 0,
    confirmed: pref?.confirmed === 1,
    template: await documentTemplate(tx, p),
  });
}
export async function loadCommercialDocument(
  tx: Database,
  p: Principal,
  id: string,
  lock = false,
) {
  return storedDocument.parse(
    (
      await tx.query(
        "SELECT * FROM commercial_documents WHERE business_id=$1 AND id=$2" +
          (lock ? " FOR UPDATE" : ""),
        [p.businessId, id],
      )
    ).rows[0] ?? fail(404, "Document not found"),
  );
}
export async function commercialRecord(tx: Database, p: Principal, id: string) {
  const row = await loadCommercialDocument(tx, p, id);
  const file = (
    await tx.query(
      "SELECT pdf_hash FROM commercial_document_files WHERE business_id=$1 AND document_id=$2",
      [p.businessId, id],
    )
  ).rows[0];
  const credited =
    (
      await tx.query(
        "SELECT id FROM commercial_documents WHERE business_id=$1 AND source_invoice_id=$2 AND status='approved'",
        [p.businessId, id],
      )
    ).rows.length > 0;
  return commercialDocument.parse({
    id: row.id,
    version: row.version,
    status: row.status,
    contentHash: row.content_hash,
    snapshot: row.payload,
    createdAt: row.created_at,
    number: row.number,
    approvedAt: row.approved_at,
    approvedBy: row.approved_by,
    pdfHash: file?.pdf_hash ?? null,
    templateConfirmed: (await documentPreference(tx, p)).confirmed,
    credited,
  });
}
export function bytesBase64(bytes: Uint8Array) {
  let text = "";
  for (const b of bytes) {
    text += String.fromCharCode(b);
  }
  return btoa(text);
}
export function base64Bytes(text: string) {
  return Uint8Array.from(atob(text), (c) => c.charCodeAt(0));
}
export async function bytesHash(bytes: Uint8Array) {
  const copy = new Uint8Array(bytes);
  return Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", copy)))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

/** Metadata only: a model can recognize past owner-selected styles without bank contents or image URLs. */
export async function documentStyleContext(tx: Database, p: Principal) {
  const preference = await documentPreference(tx, p);
  const versions = z
    .array(z.object({ version: z.number().int(), payload: templateSpec }))
    .parse(
      (
        await tx.query(
          "SELECT DISTINCT v.version,v.payload FROM document_template_versions v JOIN audit a ON a.business_id=v.business_id AND a.entity_id=v.id AND a.kind='document.template.activated' WHERE v.business_id=$1 AND v.customized=1 ORDER BY v.version DESC LIMIT 5",
          [p.businessId],
        )
      ).rows,
    );
  const { logoAssetId, ...spec } = preference.template.spec;
  return {
    id: preference.template.id,
    version: preference.template.version,
    customized: preference.template.customized,
    confirmed: preference.confirmed,
    ...spec,
    hasLogo: logoAssetId !== null,
    previouslyCustomized: versions.length > 0,
    previousCustomizations: versions.map((v) => ({
      version: v.version,
      layout: v.payload.layout,
      logoPosition: v.payload.logoPosition,
      bankPosition: v.payload.bankPosition,
    })),
  };
}
