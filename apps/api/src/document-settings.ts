import { z } from "zod";
import { documentProfile } from "../../../packages/domain/src/documents";
import {
  defaultTemplate,
  templateChanges,
} from "../../../packages/domain/src/document-templates";
import { type Services, id, fail } from "./context";
import type { Principal } from "../../../packages/domain/src/index";
import { canonical, digest } from "./providers";
import {
  documentOwner,
  documentPreference,
  documentTemplate,
  loadDocumentProfile,
  lockDocuments,
} from "./document-records";

export async function saveDocumentProfile(
  s: Services,
  p: Principal,
  input: z.infer<typeof documentProfile>,
) {
  return s.scoped(p, async (tx) => {
    await lockDocuments(tx, p);
    await documentOwner(tx, p);
    const current = await loadDocumentProfile(tx, p);
    if (input.version !== current.version) {
      fail(409, "Business details changed. Reload before saving");
    }
    const saved = documentProfile.parse({
      ...current,
      ...input,
      version: current.version + 1,
    });
    await tx.query(
      "INSERT INTO document_profiles(business_id,version,payload) VALUES($1,$2,$3) ON CONFLICT(business_id) DO UPDATE SET version=$2,payload=$3",
      [p.businessId, saved.version, JSON.stringify(saved)],
    );
    await s.audit(tx, p, "document.profile.updated", p.businessId, {
      version: saved.version,
    });
    return saved;
  });
}
export const customizationInput = z
  .object({
    operation: z.uuid(),
    preferenceVersion: z.number().int().nonnegative(),
    changes: templateChanges,
    reset: z.boolean().default(false),
  })
  .strict();
export async function proposeTemplate(
  s: Services,
  p: Principal,
  input: z.infer<typeof customizationInput>,
) {
  return s.scoped(p, async (tx) => {
    await lockDocuments(tx, p);
    await documentOwner(tx, p);
    const hash = await digest(canonical(input));
    const existing = (
      await tx.query(
        "SELECT id,input_hash,created_by FROM document_template_versions WHERE business_id=$1 AND operation_id=$2",
        [p.businessId, input.operation],
      )
    ).rows[0];
    if (existing) {
      if (existing.input_hash !== hash || existing.created_by !== p.userId) {
        fail(409, "Template operation already used for different changes");
      }
      return documentTemplate(tx, p, z.string().parse(existing.id));
    }
    const pref = await documentPreference(tx, p);
    if (pref.version !== input.preferenceVersion) {
      fail(409, "The default template changed. Reload before customizing");
    }
    const spec = {
      ...(input.reset ? defaultTemplate : pref.template.spec),
      ...input.changes,
    };
    if (spec.logoAssetId) {
      if (
        !(
          await tx.query(
            "SELECT id FROM document_assets WHERE business_id=$1 AND id=$2 AND purpose='logo'",
            [p.businessId, spec.logoAssetId],
          )
        ).rows.length
      ) {
        fail(400, "Choose this business's uploaded logo");
      }
    }
    const last = z
      .number()
      .int()
      .parse(
        (
          await tx.query(
            "SELECT coalesce(max(version),0)::integer AS version FROM document_template_versions WHERE business_id=$1",
            [p.businessId],
          )
        ).rows[0]?.version,
      );
    const templateId = id(),
      specHash = await digest(canonical(spec));
    await tx.query(
      "INSERT INTO document_template_versions(id,business_id,version,parent_id,base_id,customized,payload,content_hash,operation_id,input_hash,created_by) VALUES($1,$2,$3,$4,'margaret-standard-v1',$5,$6,$7,$8,$9,$10)",
      [
        templateId,
        p.businessId,
        last + 1,
        pref.template.version === 0 ? null : pref.template.id,
        canonical(spec) === canonical(defaultTemplate) ? 0 : 1,
        JSON.stringify(spec),
        specHash,
        input.operation,
        hash,
        p.userId,
      ],
    );
    if (spec.logoAssetId) {
      await tx.query(
        "INSERT INTO document_logo_references(business_id,template_id,asset_id) VALUES($1,$2,$3)",
        [p.businessId, templateId, spec.logoAssetId],
      );
    }
    await s.audit(tx, p, "document.template.proposed", templateId, {
      version: last + 1,
      hash: specHash,
    });
    return documentTemplate(tx, p, templateId);
  });
}
export async function activateTemplate(
  s: Services,
  p: Principal,
  templateId: string,
  expectedVersion: number,
) {
  return s.scoped(p, async (tx) => {
    await lockDocuments(tx, p);
    await documentOwner(tx, p);
    const pref = await documentPreference(tx, p);
    if (pref.confirmed && pref.template.id === templateId) {
      return pref;
    }
    if (pref.version !== expectedVersion) {
      fail(
        409,
        "The default template changed. Review the current version first",
      );
    }
    const chosen = await documentTemplate(tx, p, templateId);
    if (chosen.version > 0) {
      const row = (
        await tx.query(
          "SELECT parent_id FROM document_template_versions WHERE business_id=$1 AND id=$2",
          [p.businessId, templateId],
        )
      ).rows[0];
      if (
        row?.parent_id !==
        (pref.template.version === 0 ? null : pref.template.id)
      ) {
        fail(
          409,
          "These changes were based on an older template. Reapply them to the current style",
        );
      }
    }
    await tx.query(
      "INSERT INTO document_template_preferences(business_id,version,template_id,confirmed) VALUES($1,$2,$3,1) ON CONFLICT(business_id) DO UPDATE SET version=$2,template_id=$3,confirmed=1",
      [p.businessId, pref.version + 1, chosen.version === 0 ? null : chosen.id],
    );
    await s.audit(tx, p, "document.template.activated", chosen.id, {
      version: chosen.version,
      hash: chosen.hash,
      preferenceVersion: pref.version + 1,
    });
    return documentPreference(tx, p);
  });
}
