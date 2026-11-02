import { beforeAll, afterAll, describe, expect, it } from "vitest";
import { createHash } from "node:crypto";
import { writeFile } from "node:fs/promises";
import jpeg from "jpeg-js";
import { workspace } from "./helpers/workspace";
import {
  commercialDocument,
  documentProfile,
  documentWrite,
} from "../packages/domain/src/documents";
import {
  templatePreference,
  templateSnapshot,
} from "../packages/domain/src/document-templates";

let f: Awaited<ReturnType<typeof workspace>>;
beforeAll(async () => {
  f = await workspace();
  const response = await f.request("/api/document-profile", "PUT", {
    version: 0,
    legalName: "Example Garden Works",
    address: "1 Test Road\nDublin\nIreland",
    contact: "",
    displayEmail: "office@example.test",
    phone: "+353 1 555 0100",
    terms: "Payment within 14 days.",
    vatStatus: "registered",
    vatNumber: "IE-TEST",
    defaultTaxBps: 2300,
    paymentDetails:
      "Bank transfer\nUse the document number as payment reference.",
  });
  expect(response.status).toBe(200);
});
afterAll(async () => {
  if (f) {
    await f.close();
  }
});
async function body(kind: "estimate" | "quote" | "invoice" = "estimate") {
  const job = await f.createJob();
  const profile = documentProfile.parse(
    await (await f.request("/api/document-profile")).json(),
  );
  return documentWrite.parse({
    operation: crypto.randomUUID(),
    sourceDocumentId: null,
    kind,
    context: {
      jobId: job.id,
      customerId: job.customer_id,
      contextVersion: job.context_version,
      jobVersion: job.version,
    },
    profileVersion: profile.version,
    issueDate: "2026-11-02",
    supplyDate: kind === "invoice" ? "2026-11-01" : null,
    dueDate: null,
    billToAddress: "12 Sample Lane\nDublin 2\nIreland",
    customerVatNumber: "",
    workDescription: "Prepare the gate, repair timber and apply two coats.",
    notes: "Additional work requires a separate agreement.",
    lines: [
      {
        description: "Gate preparation and finishing",
        quantity: "1.5",
        unitPrice: "100.00",
        taxBps: null,
      },
    ],
    photos: [],
    templateId: null,
  });
}
async function create(input: Awaited<ReturnType<typeof body>>) {
  const response = await f.request("/api/documents", "POST", input);
  expect(response.status, await response.clone().text()).toBe(201);
  return commercialDocument.parse(await response.json());
}
async function approve(doc: ReturnType<typeof commercialDocument.parse>) {
  return f.request(`/api/documents/${doc.id}/approve`, "POST", {
    version: doc.version,
    contentHash: doc.contentHash,
  });
}
async function chooseDefault() {
  const preferences = await f.request(
    "/api/document-templates/margaret-standard-v1/activate",
    "POST",
    { preferenceVersion: 0 },
  );
  expect(preferences.status).toBe(200);
}
function photoBytes() {
  const data = new Uint8Array(200 * 120 * 4);
  for (let i = 0; i < data.length; i += 4) {
    data[i] = 75;
    data[i + 1] = 115;
    data[i + 2] = 60;
    data[i + 3] = 255;
  }
  return new Uint8Array(
    jpeg.encode(
      { width: 200, height: 120, data, comments: ["PRIVATE GPS METADATA"] },
      75,
    ).data,
  );
}
async function upload(
  input: Awaited<ReturnType<typeof body>>,
  purpose = "photo",
) {
  const query = new URLSearchParams({
    operation: crypto.randomUUID(),
    purpose,
    ...(purpose === "photo"
      ? {
          jobId: input.context.jobId,
          customerId: input.context.customerId,
          contextVersion: String(input.context.contextVersion),
          jobVersion: String(input.context.jobVersion),
        }
      : {}),
  });
  const response = await f.app.request(
    "http://localhost/api/document-assets?" + query,
    {
      method: "POST",
      headers: {
        Authorization: "Bearer fixture",
        "Content-Type": "image/jpeg",
      },
      body: photoBytes(),
    },
  );
  expect(response.status, await response.clone().text()).toBe(201);
  const result: unknown = await response.json();
  if (
    !result ||
    typeof result !== "object" ||
    !("id" in result) ||
    typeof result.id !== "string"
  ) {
    throw Error("Missing photo id");
  }
  return result.id;
}

describe("Exact document approval and immutable PDF records", () => {
  it("prepares itemised drafts with deterministic totals and asks about the first template", async () => {
    const input = await body(),
      doc = await create(input);
    expect(doc.snapshot).toMatchObject({
      net: 15000,
      tax: 3450,
      total: 18450,
      currency: "EUR",
      seller: { version: 1 },
    });
    expect(doc.templateConfirmed).toBe(false);
    expect((await approve(doc)).status).toBe(409);
    expect(doc.number).toBeNull();
    expect(doc.pdfHash).toBeNull();
    const preview = await f.request(`/api/documents/${doc.id}/pdf`);
    expect(preview.headers.get("Content-Type")).toBe("application/pdf");
    expect(
      Buffer.from(await preview.arrayBuffer())
        .subarray(0, 5)
        .toString(),
    ).toBe("%PDF-");
    await chooseDefault();
  });
  it("approves once under concurrent retries and always downloads identical original bytes", async () => {
    const input = await body("invoice"),
      doc = await create(input);
    const results = await Promise.all([approve(doc), approve(doc)]);
    expect(results.map((r) => r.status)).toEqual([200, 200]);
    const issued = commercialDocument.parse(await results[0]?.json());
    const replay = await create(input);
    expect(replay.id).toBe(doc.id);
    expect(replay.status).toBe("approved");
    const first = Buffer.from(
      await (await f.request(`/api/documents/${doc.id}/pdf`)).arrayBuffer(),
    );
    const second = Buffer.from(
      await (await f.request(`/api/documents/${doc.id}/pdf`)).arrayBuffer(),
    );
    expect(first.equals(second)).toBe(true);
    expect(createHash("sha256").update(first).digest("hex")).toBe(
      issued.pdfHash,
    );
    expect(issued.number).toBe("M-INV-000001");
    expect(
      (
        await f.db.query(
          "SELECT id FROM audit WHERE business_id=$1 AND kind='document.approved' AND entity_id=$2",
          ["local-business", doc.id],
        )
      ).rows,
    ).toHaveLength(1);
    await expect(
      f.db.query("UPDATE commercial_documents SET total=0 WHERE id=$1", [
        doc.id,
      ]),
    ).rejects.toThrow("Immutable document record");
    await expect(
      f.db.query(
        "UPDATE commercial_document_files SET data_base64='changed' WHERE document_id=$1",
        [doc.id],
      ),
    ).rejects.toThrow("Immutable");
    await writeFile("/tmp/margaret-document-invoice.pdf", first);
  });
  it("rejects stale approval after draft edits, replays an uncertain edit, and preserves history", async () => {
    const original = await create(await body());
    const edit = {
      version: original.version,
      contentHash: original.contentHash,
      input: {
        ...(await body()),
        context: original.snapshot.context,
        operation: crypto.randomUUID(),
      },
    };
    const changed = await f.request(
      `/api/documents/${original.id}`,
      "PATCH",
      edit,
    );
    expect(changed.status, await changed.clone().text()).toBe(200);
    const updated = commercialDocument.parse(await changed.json());
    expect(updated.version).toBe(2);
    expect((await approve(original)).status).toBe(409);
    expect(
      (await f.request(`/api/documents/${original.id}`, "PATCH", edit)).status,
    ).toBe(200);
    expect(
      (await f.request(`/api/documents/${original.id}/history`)).status,
    ).toBe(200);
    await expect(
      f.db.query(
        "DELETE FROM commercial_document_versions WHERE document_id=$1",
        [original.id],
      ),
    ).rejects.toThrow("Immutable");
    expect(
      (
        await f.request(`/api/documents/${original.id}`, "PATCH", {
          ...edit,
          input: { ...edit.input, notes: "Different" },
        })
      ).status,
    ).toBe(409);
  });
  it("blocks changed customer links and price access across businesses and roles", async () => {
    const input = await body(),
      doc = await create(input),
      otherJob = await f.createJob();
    await f.request(`/api/jobs/${input.context.jobId}/customer`, "POST", {
      customerId: otherJob.customer_id,
      version: 1,
    });
    expect((await approve(doc)).status).toBe(409);
    expect(
      (
        await f.request(
          `/api/documents?jobId=${input.context.jobId}&customerId=${input.context.customerId}&contextVersion=1`,
        )
      ).status,
    ).toBe(409);
    await f.db.query(
      "INSERT INTO memberships VALUES('other-business','local-owner','owner')",
    );
    expect(
      (
        await f.request(`/api/documents/${doc.id}`, "GET", undefined, {
          "X-Business-Id": "other-business",
        })
      ).status,
    ).toBe(404);
    await f.db.query(
      "UPDATE memberships SET role='crew' WHERE business_id='local-business'",
    );
    try {
      expect((await f.request(`/api/documents/${doc.id}/pdf`)).status).toBe(
        403,
      );
    } finally {
      await f.db.query(
        "UPDATE memberships SET role='owner' WHERE business_id='local-business'",
      );
    }
  });
  it("retains photos only for their exact job/customer, strips metadata and embeds them in estimates", async () => {
    const input = await body(),
      assetId = await upload(input);
    const bytes = Buffer.from(
      await (await f.request(`/api/document-assets/${assetId}`)).arrayBuffer(),
    );
    expect(bytes.includes(Buffer.from("PRIVATE GPS METADATA"))).toBe(false);
    const doc = await create({
      ...input,
      photos: [{ id: assetId, caption: "Existing gate before preparation" }],
    });
    const issuedResponse = await approve(doc);
    expect(issuedResponse.status, await issuedResponse.clone().text()).toBe(
      200,
    );
    await writeFile(
      "/tmp/margaret-document-estimate.pdf",
      Buffer.from(
        await (await f.request(`/api/documents/${doc.id}/pdf`)).arrayBuffer(),
      ),
    );
    const wrong = await body();
    expect(
      (
        await f.request("/api/documents", "POST", {
          ...wrong,
          photos: [{ id: assetId, caption: "" }],
        })
      ).status,
    ).toBe(409);
    expect(
      (
        await f.request("/api/documents", "POST", {
          ...(await body("invoice")),
          photos: [{ id: assetId, caption: "" }],
        })
      ).status,
    ).toBe(400);
  });
  it("versions and remembers custom templates while issued PDFs retain their previous style", async () => {
    const doc = await create(await body()),
      issued = commercialDocument.parse(await (await approve(doc)).json());
    const before = Buffer.from(
      await (await f.request(`/api/documents/${doc.id}/pdf`)).arrayBuffer(),
    );
    const proposed = await f.request("/api/document-templates", "POST", {
      operation: crypto.randomUUID(),
      preferenceVersion: 1,
      changes: {
        layout: "letterhead",
        logoPosition: "right",
        bankPosition: "footer",
        accent: "forest",
      },
    });
    expect(proposed.status, await proposed.clone().text()).toBe(201);
    const custom = templateSnapshot.parse(await proposed.json());
    expect(custom.customized).toBe(true);
    expect(
      (
        await f.request(
          `/api/document-templates/${custom.id}/activate`,
          "POST",
          { preferenceVersion: 1 },
        )
      ).status,
    ).toBe(200);
    const envelope = (await (
      await f.request("/api/document-templates")
    ).json()) as unknown;
    const pref = templatePreference.parse(
      envelope && typeof envelope === "object" && "preference" in envelope
        ? envelope.preference
        : null,
    );
    expect(pref.template.id).toBe(custom.id);
    expect(pref.confirmed).toBe(true);
    const fresh = await create(await body());
    expect(fresh.snapshot.template.id).toBe(custom.id);
    const after = Buffer.from(
      await (await f.request(`/api/documents/${doc.id}/pdf`)).arrayBuffer(),
    );
    expect(before.equals(after)).toBe(true);
    expect(issued.pdfHash).toBe(
      createHash("sha256").update(after).digest("hex"),
    );
  });
  it("creates a full credit without rewriting an invoice and prevents duplicate full credits", async () => {
    const invoice = commercialDocument.parse(
      await (await approve(await create(await body("invoice")))).json(),
    );
    const request = {
      operation: crypto.randomUUID(),
      issueDate: "2026-11-03",
      reason: "Full cancellation before replacement",
    };
    const creditResponse = await f.request(
      `/api/documents/${invoice.id}/credit`,
      "POST",
      request,
    );
    expect(creditResponse.status, await creditResponse.clone().text()).toBe(
      201,
    );
    const credit = commercialDocument.parse(await creditResponse.json());
    expect(credit.snapshot.total).toBe(invoice.snapshot.total);
    expect((await approve(credit)).status).toBe(200);
    expect(
      (await f.request(`/api/documents/${invoice.id}/credit`, "POST", request))
        .status,
    ).toBe(201);
    expect(
      (
        await f.request(`/api/documents/${invoice.id}/credit`, "POST", {
          ...request,
          operation: crypto.randomUUID(),
        })
      ).status,
    ).toBe(409);
    const original = commercialDocument.parse(
      await (await f.request(`/api/documents/${invoice.id}`)).json(),
    );
    expect(original.pdfHash).toBe(invoice.pdfHash);
    expect(original.credited).toBe(true);
  });
});
