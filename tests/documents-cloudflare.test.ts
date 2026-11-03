import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { z } from "zod";
import { commercialDocument } from "../packages/domain/src/documents";
import { jobRecord } from "../packages/domain/src/contracts";
import { cloudflareWorkspace } from "./helpers/cloudflare";

describe("Document PDFs inside private Cloudflare SQLite", () => {
  let runtime: Awaited<ReturnType<typeof cloudflareWorkspace>>;
  beforeAll(async () => {
    runtime = await cloudflareWorkspace();
  }, 60000);
  afterAll(async () => {
    if (runtime) {
      await runtime.close();
    }
  });
  it("renders the embedded font in workerd, keeps original bytes and denies another workspace", async () => {
    const account = await runtime.login();
    const business = z.object({ id: z.string() }).parse(
      await (
        await account.request("/api/businesses", "POST", {
          name: "Document test business",
          country: "IE",
        })
      ).json(),
    ).id;
    const request = (path: string, method = "GET", body?: unknown) =>
      account.request(path, method, body, business);
    const job = z
      .object({
        id: z.string(),
        customer_id: z.string(),
        context_version: z.number(),
        version: z.number(),
      })
      .parse(
        await (
          await request("/api/jobs", "POST", {
            customer: "Customer one",
            title: "Repair gate",
            trade: "painting",
          })
        ).json(),
      );
    // Simulate a pilot workspace created before the document feature existed.
    const storage = await runtime.mf.unsafeGetDurableObjectStorage(
      "margaret-test",
      "BusinessWorkspace",
      { name: business },
    );
    for (const table of [
      "document_photo_references",
      "document_logo_references",
      "commercial_document_files",
      "commercial_document_versions",
      "commercial_documents",
      "commercial_document_counters",
      "document_template_preferences",
      "document_template_versions",
      "document_assets",
      "document_profiles",
    ]) {
      await storage.exec("DROP TABLE " + table);
    }
    expect((await request("/api/documents")).status).toBe(200);
    expect(
      z
        .object({ id: z.string() })
        .parse(await (await request(`/api/jobs/${job.id}`)).json()).id,
    ).toBe(job.id);
    const profile = await request("/api/document-profile", "PUT", {
      version: 0,
      legalName: "Test Garden Works",
      address: "1 Test Road\nDublin",
      contact: "office@example.test",
      vatStatus: "not_registered",
      vatNumber: "",
      defaultTaxBps: 0,
      paymentDetails: "Bank transfer",
      displayEmail: "accounts@example.test",
      phone: "+353 1 555 0100",
      terms: "Payment within 14 days.",
    });
    expect(profile.status).toBe(200);
    expect(
      (
        await request(
          "/api/document-templates/margaret-standard-v1/activate",
          "POST",
          { preferenceVersion: 0 },
        )
      ).status,
    ).toBe(200);
    const response = await request("/api/documents", "POST", {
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
      workDescription: "Repair and paint gate",
      notes: "",
      lines: [
        {
          description: "Work",
          quantity: "1.5",
          unitPrice: "100.00",
          taxBps: null,
        },
      ],
      photos: [],
      templateId: null,
    });
    expect(response.status).toBe(201);
    const doc = commercialDocument.parse(await response.json());
    expect(doc.snapshot.seller).toMatchObject({
      displayEmail: "accounts@example.test",
      phone: "+353 1 555 0100",
      terms: "Payment within 14 days.",
    });
    const approved = await request(`/api/documents/${doc.id}/approve`, "POST", {
      version: doc.version,
      contentHash: doc.contentHash,
    });
    expect(approved.status, await approved.clone().text()).toBe(200);
    const record = commercialDocument.parse(await approved.json());
    expect(record.number).toBe("M-INV-000001");
    expect(
      (await request(`/api/documents/${doc.id}/pdf?version=${doc.version + 1}`))
        .status,
    ).toBe(409);
    const first = await request(
      `/api/documents/${doc.id}/pdf?version=${doc.version}`,
    );
    expect(first.status).toBe(200);
    const original = new Uint8Array(await first.arrayBuffer());
    expect(new TextDecoder().decode(original.slice(0, 5))).toBe("%PDF-");
    const second = new Uint8Array(
      await (await request(`/api/documents/${doc.id}/pdf`)).arrayBuffer(),
    );
    expect(second).toEqual(original);
    expect(first.headers.get("X-Document-SHA256")).toBe(record.pdfHash);
    const updated = await request("/api/document-profile", "PUT", {
      ...doc.snapshot.seller,
      displayEmail: "changed@example.test",
      phone: "",
      terms: "Different future terms.",
    });
    expect(updated.status).toBe(200);
    const unchanged = commercialDocument.parse(
      await (await request(`/api/documents/${doc.id}`)).json(),
    );
    expect(unchanged.snapshot).toEqual(doc.snapshot);
    await expect(
      storage.exec(
        "UPDATE commercial_document_files SET pdf_hash=? WHERE document_id=?",
        "0".repeat(64),
        doc.id,
      ),
    ).rejects.toThrow();
    await expect(
      storage.exec("DELETE FROM commercial_documents WHERE id=?", doc.id),
    ).rejects.toThrow();
    await expect(
      storage.exec(
        "DELETE FROM commercial_document_versions WHERE document_id=?",
        doc.id,
      ),
    ).rejects.toThrow();
    await runtime.mf.unsafeEvictDurableObject(
      "margaret-test",
      "BusinessWorkspace",
      { name: business },
    );
    const afterRestart = new Uint8Array(
      await (await request(`/api/documents/${doc.id}/pdf`)).arrayBuffer(),
    );
    expect(afterRestart).toEqual(original);
    const currentJob = jobRecord.parse(
      await (await request(`/api/jobs/${job.id}`)).json(),
    );
    expect(
      (
        await request(`/api/jobs/${job.id}/archive`, "POST", {
          operation: crypto.randomUUID(),
          customerId: job.customer_id,
          contextVersion: job.context_version,
          version: currentJob.version,
          archived: true,
        })
      ).status,
    ).toBe(200);
    expect(
      new Uint8Array(
        await (await request(`/api/documents/${doc.id}/pdf`)).arrayBuffer(),
      ),
    ).toEqual(original);

    const other = await runtime.login();
    expect(
      (
        await other.request(
          `/api/documents/${doc.id}/pdf`,
          "GET",
          undefined,
          business,
        )
      ).status,
    ).toBe(403);
    expect(
      (await request(`/api/documents/${doc.id}`, "PATCH", {})).status,
    ).toBe(400);
  }, 30000);
});
