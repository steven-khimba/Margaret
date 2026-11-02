import {
  documentSnapshot,
  calculateDocumentLines,
} from "../../../packages/domain/src/documents";
import type { Services } from "./context";
import type { Principal } from "../../../packages/domain/src/index";
import { z } from "zod";
import {
  documentTemplate,
  loadCommercialDocument,
  loadDocumentProfile,
} from "./document-records";
import { pdfImages } from "./document-approval";
import { renderDocumentPdf } from "./document-pdf";
import { canonical, digest } from "./providers";

export async function templatePreview(
  s: Services,
  p: Principal,
  templateId: string,
  documentId?: string,
) {
  return s.scoped(p, async (tx) => {
    const template = await documentTemplate(tx, p, templateId);
    let snapshot;
    if (documentId) {
      snapshot = {
        ...(await loadCommercialDocument(tx, p, documentId)).payload,
        template,
      };
    } else {
      const seller = await loadDocumentProfile(tx, p);
      const business = z
        .object({
          country: z.enum(["IE", "GB"]),
          currency: z.enum(["EUR", "GBP"]),
        })
        .parse(
          (
            await tx.query(
              "SELECT country,currency FROM businesses WHERE id=$1",
              [p.businessId],
            )
          ).rows[0],
        );
      snapshot = documentSnapshot.parse({
        kind: "estimate",
        context: {
          jobId: "sample",
          customerId: "sample",
          contextVersion: 1,
          jobVersion: 1,
        },
        seller: {
          ...seller,
          paymentDetails:
            seller.paymentDetails || "Your payment details will appear here.",
        },
        customer: {
          id: "sample",
          version: 1,
          name: "Sample customer",
          address: "Sample billing address",
          vatNumber: "",
        },
        jobTitle: "Garden and gate improvements",
        jobSite: "Sample job address",
        ...business,
        issueDate: new Date().toISOString().slice(0, 10),
        supplyDate: null,
        dueDate: null,
        workDescription:
          "Prepare the existing gate, repair the timber and apply two finishing coats.",
        notes:
          seller.terms ||
          "Sample layout for your business. This is a preview, not an issued document.",
        photos: [],
        template,
        ...calculateDocumentLines(
          [
            {
              description: "Preparation and repair",
              quantity: "1",
              unitPrice: "300.00",
              taxBps: null,
            },
            {
              description: "Materials and finish",
              quantity: "2",
              unitPrice: "75.00",
              taxBps: null,
            },
          ],
          seller.defaultTaxBps,
        ),
        sourceDocumentId: null,
        sourceNumber: null,
      });
    }
    return renderDocumentPdf(
      snapshot,
      {
        documentId: documentId ?? "TEMPLATE-PREVIEW",
        version: template.version,
        number: null,
        approvedAt: null,
        recordHash: await digest(canonical(snapshot)),
      },
      await pdfImages(tx, p, snapshot),
    );
  });
}
