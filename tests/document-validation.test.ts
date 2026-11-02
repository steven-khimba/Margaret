import { expect, it } from "vitest";
import {
  commercialDocument,
  calculateDocumentLines,
} from "../packages/domain/src/documents";
import { workspace } from "./helpers/workspace";

const profile = {
  version: 0,
  legalName: "Example Garden Works",
  address: "1 Test Road, Dublin",
  contact: "",
  vatStatus: "registered",
  vatNumber: "IE-TEST",
  defaultTaxBps: 2300,
  paymentDetails: "Bank transfer",
};
async function setup() {
  const f = await workspace();
  const job = await f.createJob();
  await f.request("/api/document-profile", "PUT", profile);
  await f.request(
    "/api/document-templates/margaret-standard-v1/activate",
    "POST",
    { preferenceVersion: 0 },
  );
  const body = {
    operation: crypto.randomUUID(),
    sourceDocumentId: null,
    kind: "invoice",
    context: {
      jobId: job.id,
      customerId: job.customer_id,
      contextVersion: job.context_version,
      jobVersion: job.version,
    },
    profileVersion: 1,
    issueDate: "2026-11-02",
    supplyDate: "2026-11-01",
    dueDate: null,
    billToAddress: "2 Test Road, Dublin",
    customerVatNumber: "",
    workDescription: "Paint gate",
    notes: "",
    lines: [
      {
        description: "Work",
        quantity: "0.125",
        unitPrice: "19.99",
        taxBps: null,
      },
    ],
    photos: [],
    templateId: null,
  };
  return { f, body };
}
it("rounds decimal quantities and each VAT line deterministically in minor units", () => {
  const actual = calculateDocumentLines(
    [
      { description: "A", quantity: "0.125", unitPrice: "19.99", taxBps: null },
      { description: "B", quantity: "3", unitPrice: "0.01", taxBps: 2300 },
    ],
    1350,
  );
  expect(actual.lines[0]).toMatchObject({
    quantityMilli: 125,
    unitMinor: 1999,
    net: 250,
    tax: 34,
    taxBps: 1350,
  });
  expect(actual).toMatchObject({ net: 253, tax: 35, total: 288 });
});
it("rejects stale business details at approval and cannot reuse their old profile version", async () => {
  const { f, body } = await setup();
  try {
    const doc = commercialDocument.parse(
      await (await f.request("/api/documents", "POST", body)).json(),
    );
    await f.request("/api/document-profile", "PUT", {
      ...profile,
      version: 1,
      paymentDetails: "Changed owner details",
    });
    expect(
      (
        await f.request(`/api/documents/${doc.id}/approve`, "POST", {
          version: doc.version,
          contentHash: doc.contentHash,
        })
      ).status,
    ).toBe(409);
    expect(
      (
        await f.request("/api/documents", "POST", {
          ...body,
          operation: crypto.randomUUID(),
        })
      ).status,
    ).toBe(409);
    expect(
      (await f.db.query("SELECT * FROM commercial_document_files")).rows,
    ).toHaveLength(0);
    expect(
      commercialDocument.parse(
        await (await f.request(`/api/documents/${doc.id}`)).json(),
      ).status,
    ).toBe("draft");
  } finally {
    await f.close();
  }
});
it("fails unsupported PDF characters without issuing a number and lets the exact draft be corrected", async () => {
  const { f, body } = await setup();
  try {
    const doc = commercialDocument.parse(
      await (
        await f.request("/api/documents", "POST", { ...body, notes: "Gate 🌳" })
      ).json(),
    );
    const failed = await f.request(`/api/documents/${doc.id}/approve`, "POST", {
      version: doc.version,
      contentHash: doc.contentHash,
    });
    expect(failed.status).toBe(400);
    expect(
      (await f.db.query("SELECT * FROM commercial_document_counters")).rows,
    ).toHaveLength(0);
    const edited = commercialDocument.parse(
      await (
        await f.request(`/api/documents/${doc.id}`, "PATCH", {
          version: doc.version,
          contentHash: doc.contentHash,
          input: { ...body, operation: crypto.randomUUID() },
        })
      ).json(),
    );
    const approved = commercialDocument.parse(
      await (
        await f.request(`/api/documents/${doc.id}/approve`, "POST", {
          version: edited.version,
          contentHash: edited.contentHash,
        })
      ).json(),
    );
    expect(approved.number).toBe("M-INV-000001");
  } finally {
    await f.close();
  }
});
it("keeps ordinary requests small and rejects oversized or invalid photo bodies", async () => {
  const { f, body } = await setup();
  try {
    expect(
      (
        await f.request("/api/documents", "POST", {
          ...body,
          notes: "x".repeat(131072),
        })
      ).status,
    ).toBe(413);
    const path =
      "http://localhost/api/document-assets?purpose=photo&operation=" +
      crypto.randomUUID();
    const headers = {
      Authorization: "Bearer fixture",
      "Content-Type": "image/jpeg",
    };
    expect(
      (
        await f.app.request(path, {
          method: "POST",
          headers,
          body: new Uint8Array(1048577),
        })
      ).status,
    ).toBe(413);
    const query = new URLSearchParams({
      purpose: "photo",
      operation: crypto.randomUUID(),
      jobId: body.context.jobId,
      customerId: body.context.customerId,
      contextVersion: "1",
      jobVersion: "1",
    });
    expect(
      (
        await f.app.request(
          "http://localhost/api/document-assets?" + query.toString(),
          { method: "POST", headers, body: new Uint8Array([1, 2, 3]) },
        )
      ).status,
    ).toBe(400);
  } finally {
    await f.close();
  }
});
