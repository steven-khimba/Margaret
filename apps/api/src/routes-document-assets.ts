import { z } from "zod";
import { documentContext } from "../../../packages/domain/src/documents";
import type { Services } from "./context";
import { fail, id } from "./context";
import { assertDocumentJob } from "./document-drafts";
import {
  documentOwner,
  lockDocuments,
  storedAsset,
  base64Bytes,
  bytesBase64,
  bytesHash,
} from "./document-records";
import { normalizeDocumentImage } from "./document-images";
import { canonical, digest } from "./providers";

const upload = z
  .object({
    operation: z.uuid(),
    purpose: z.enum(["photo", "logo"]),
    jobId: z.string().optional(),
    customerId: z.string().optional(),
    contextVersion: z.coerce.number().int().positive().optional(),
    jobVersion: z.coerce.number().int().positive().optional(),
  })
  .strict();
export function registerDocumentAssets(s: Services) {
  const { app, scoped, office } = s;
  app.post("/api/document-assets", async (c) => {
    const p = c.get("principal");
    office(p);
    const input = upload.parse(c.req.query());
    if (c.req.header("Content-Type")?.split(";")[0] !== "image/jpeg") {
      fail(415, "Upload a JPEG image");
    }
    const bytes = new Uint8Array(await c.req.arrayBuffer()),
      inputHash = await digest(
        canonical(input) + ":" + (await bytesHash(bytes)),
      );
    return c.json(
      await scoped(p, async (tx) => {
        await lockDocuments(tx, p);
        if (input.purpose === "logo") {
          await documentOwner(tx, p);
        } else {
          await assertDocumentJob(
            s,
            tx,
            p,
            documentContext.parse({
              jobId: input.jobId,
              customerId: input.customerId,
              contextVersion: input.contextVersion,
              jobVersion: input.jobVersion,
            }),
          );
        }
        const old = (
          await tx.query(
            "SELECT * FROM document_assets WHERE business_id=$1 AND operation_id=$2",
            [p.businessId, input.operation],
          )
        ).rows[0];
        if (old) {
          const asset = storedAsset.parse(old);
          if (asset.created_by !== p.userId || asset.input_hash !== inputHash) {
            fail(409, "Photo operation already belongs to different content");
          }
          return {
            id: asset.id,
            hash: asset.content_hash,
            width: asset.width,
            height: asset.height,
          };
        }
        const image = normalizeDocumentImage(bytes),
          hash = await bytesHash(image.bytes),
          assetId = id();
        await tx.query(
          "INSERT INTO document_assets(id,business_id,job_id,customer_id,context_version,purpose,width,height,content_hash,data_base64,operation_id,input_hash,created_by) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13)",
          [
            assetId,
            p.businessId,
            input.purpose === "photo" ? (input.jobId ?? null) : null,
            input.purpose === "photo" ? (input.customerId ?? null) : null,
            input.purpose === "photo" ? (input.contextVersion ?? null) : null,
            input.purpose,
            image.width,
            image.height,
            hash,
            bytesBase64(image.bytes),
            input.operation,
            inputHash,
            p.userId,
          ],
        );
        await s.audit(tx, p, "document.image.uploaded", assetId, {
          purpose: input.purpose,
          hash,
        });
        return { id: assetId, hash, width: image.width, height: image.height };
      }),
      201,
    );
  });
  app.get("/api/document-assets/:id", async (c) => {
    const p = c.get("principal");
    office(p);
    const data = await scoped(p, async (tx) => {
      const asset = storedAsset.parse(
        (
          await tx.query(
            "SELECT * FROM document_assets WHERE business_id=$1 AND id=$2",
            [p.businessId, c.req.param("id")],
          )
        ).rows[0] ?? fail(404, "Image not found"),
      );
      const bytes = base64Bytes(asset.data_base64);
      if ((await bytesHash(bytes)) !== asset.content_hash) {
        throw new Error("Image fingerprint mismatch");
      }
      return bytes;
    });
    return c.body(new Uint8Array(data), 200, {
      "Content-Type": "image/jpeg",
      "Cache-Control": "no-store",
    });
  });
}
