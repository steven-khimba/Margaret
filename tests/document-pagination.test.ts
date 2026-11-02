import { afterEach, expect, it, vi } from "vitest";
import { writeFile } from "node:fs/promises";
import { PDFDocument } from "pdf-lib";
import { documentSnapshot } from "../packages/domain/src/documents";
import { defaultTemplate } from "../packages/domain/src/document-templates";
import { DocumentPdfLayout } from "../apps/api/src/document-pdf-layout";
import { renderDocumentPdf } from "../apps/api/src/document-pdf";

afterEach(() => vi.restoreAllMocks());

it.each(["classic", "compact", "letterhead"] as const)(
  "%s keeps every long description and payment line within the printed page",
  async (layout) => {
    const description = Array.from(
      { length: 75 },
      (_, i) => `L${String(i + 1).padStart(2, "0")}`,
    );
    const payment = Array.from({ length: 80 }, (_, i) => `Payment ${i + 1}`);
    const snapshot = documentSnapshot.parse({
      kind: "invoice",
      context: {
        jobId: "job",
        customerId: "customer",
        contextVersion: 1,
        jobVersion: 1,
      },
      seller: {
        version: 1,
        legalName: "Pagination fixture",
        address: "Dublin",
        contact: "",
        vatStatus: "not_registered",
        vatNumber: "",
        defaultTaxBps: 0,
        paymentDetails: payment.join("\n"),
      },
      customer: {
        id: "customer",
        version: 1,
        name: "Test customer",
        address: "Dublin",
        vatNumber: "",
      },
      jobTitle:
        "A long job title that must wrap within the page margins without losing any agreed work ".repeat(
          2,
        ),
      jobSite: "",
      currency: "EUR",
      country: "IE",
      issueDate: "2026-11-02",
      supplyDate: "2026-11-02",
      dueDate: null,
      workDescription: "",
      notes: "Notes after all line items.",
      lines: [
        {
          description: description.join("\n"),
          quantityMilli: 2000,
          unitMinor: 12345,
          taxBps: 0,
          net: 24690,
          tax: 0,
        },
      ],
      photos: [],
      template: {
        id: "test",
        version: 1,
        baseId: "margaret-standard-v1",
        customized: true,
        hash: "a".repeat(64),
        spec: { ...defaultTemplate, layout, bankPosition: "footer" },
      },
      net: 24690,
      tax: 0,
      total: 24690,
      sourceDocumentId: null,
      sourceNumber: null,
    });
    const rendered: { text: string; page: number }[] = [];
    const at = DocumentPdfLayout.prototype.at;
    vi.spyOn(DocumentPdfLayout.prototype, "at").mockImplementation(function (
      this: DocumentPdfLayout,
      text,
      x,
      y,
      size = 10,
      color = this.ink,
    ) {
      rendered.push({ text, page: this.pdf.getPageCount() });
      // Footer text has a separate reserved area. No commercial content may enter it.
      if (
        !text.startsWith("APPROVED COPY") &&
        !text.startsWith("Record SHA-256") &&
        !/^\d+ \/ \d+$/.test(text)
      ) {
        expect(y, text).toBeGreaterThanOrEqual(76);
        expect(y + size, text).toBeLessThanOrEqual(this.height - 20);
        expect(x, text).toBeGreaterThanOrEqual(this.margin - 0.01);
        expect(
          x + this.font.widthOfTextAtSize(text, size),
          text,
        ).toBeLessThanOrEqual(this.width - this.margin + 0.01);
      }
      at.call(this, text, x, y, size, color);
    });
    const bytes = await renderDocumentPdf(
      snapshot,
      {
        documentId: "document",
        version: 1,
        number: "INV-1",
        approvedAt: "2026-11-02T12:00:00Z",
        recordHash: "b".repeat(64),
      },
      { logo: null, photos: [] },
    );
    for (const text of [
      ...description,
      ...payment,
      "Notes after all line items.",
    ]) {
      expect(
        rendered.filter((item) => item.text === text),
        text,
      ).toHaveLength(1);
    }
    expect(
      new Set(
        rendered
          .filter((item) => description.includes(item.text))
          .map((item) => item.page),
      ).size,
    ).toBeGreaterThan(1);
    expect(rendered.filter((item) => item.text === "€123.45")).toHaveLength(1);
    expect((await PDFDocument.load(bytes)).getPageCount()).toBeGreaterThan(2);
    await writeFile(`/tmp/margaret-fixed-pagination-${layout}.pdf`, bytes);
  },
);
