import { test, expect } from "@playwright/test";
import { z } from "zod";
import { commercialDocument } from "../../packages/domain/src/documents";
import { signInBrowser } from "./browser-session";

test.beforeEach(signInBrowser);
test("authenticated document draft, explicit style choice, approval and original PDF", async ({
  page,
}) => {
  const headers = {
    Origin: new URL(page.url()).origin,
    "X-Business-Id":
      (await page.evaluate(() => localStorage.getItem("margaret.business"))) ||
      "",
  };
  const profilePath = "/api/document-profile";
  const profile = z
    .object({ version: z.number() })
    .parse(await (await page.request.get(profilePath, { headers })).json());
  const saved = await page.request.put(profilePath, {
    headers,
    data: {
      version: profile.version,
      legalName: "Browser Garden Works",
      address: "1 Test Road, Dublin",
      contact: "office@example.test",
      vatStatus: "not_registered",
      vatNumber: "",
      defaultTaxBps: 0,
      paymentDetails: "Bank transfer",
      displayEmail: "accounts@example.test",
      phone: "+353 1 555 0100",
      terms: "Payment within 14 days.",
    },
  });
  expect(saved.status()).toBe(200);
  const job = z
    .object({
      id: z.string(),
      customer_id: z.string(),
      context_version: z.number(),
      version: z.number(),
    })
    .parse(
      await (
        await page.request.post("/api/jobs", {
          headers: { ...headers, "Idempotency-Key": crypto.randomUUID() },
          data: {
            customer: "PDF customer",
            title: "Garden estimate",
            trade: "tree_garden",
          },
        })
      ).json(),
    );
  const created = await page.request.post("/api/documents", {
    headers,
    data: {
      operation: crypto.randomUUID(),
      sourceDocumentId: null,
      kind: "estimate",
      context: {
        jobId: job.id,
        customerId: job.customer_id,
        contextVersion: job.context_version,
        jobVersion: job.version,
      },
      profileVersion: profile.version + 1,
      issueDate: "2026-11-02",
      supplyDate: null,
      dueDate: null,
      billToAddress: "2 Test Road, Dublin",
      customerVatNumber: "",
      workDescription: "Prepare the garden",
      notes: "Subject to site inspection",
      lines: [
        {
          description: "Garden work",
          quantity: "2.5",
          unitPrice: "75.10",
          taxBps: null,
        },
      ],
      photos: [],
      templateId: null,
    },
  });
  expect(created.status()).toBe(201);
  const doc = commercialDocument.parse(await created.json());
  expect(doc.snapshot.total).toBe(18775);
  expect(doc.snapshot.seller).toMatchObject({
    displayEmail: "accounts@example.test",
    phone: "+353 1 555 0100",
    terms: "Payment within 14 days.",
  });
  expect(doc.snapshot.notes).toBe("Subject to site inspection");
  const templates = z
    .object({
      preference: z.object({
        version: z.number(),
        template: z.object({ id: z.string() }),
      }),
    })
    .parse(
      await (
        await page.request.get("/api/document-templates", { headers })
      ).json(),
    );
  const chosen = await page.request.post(
    `/api/document-templates/${templates.preference.template.id}/activate`,
    {
      headers,
      data: { preferenceVersion: templates.preference.version },
    },
  );
  expect(chosen.status()).toBe(200);
  const approval = {
    headers,
    data: { version: doc.version, contentHash: doc.contentHash },
  };
  const approved = await page.request.post(
    `/api/documents/${doc.id}/approve`,
    approval,
  );
  expect(approved.status()).toBe(200);
  const record = commercialDocument.parse(await approved.json());
  expect(record.status).toBe("approved");
  const original = await page.request.get(`/api/documents/${doc.id}/pdf`, {
    headers,
  });
  expect(original.headers()["content-type"]).toContain("application/pdf");
  expect(original.headers()["x-document-sha256"]).toBe(record.pdfHash);
  const retry = await page.request.post(
    `/api/documents/${doc.id}/approve`,
    approval,
  );
  expect(commercialDocument.parse(await retry.json()).number).toBe(
    record.number,
  );
  const second = await page.request.get(`/api/documents/${doc.id}/pdf`, {
    headers,
  });
  expect(await second.body()).toEqual(await original.body());
});
