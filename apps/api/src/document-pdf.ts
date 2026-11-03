import { PDFDocument, rgb, type PDFImage } from "pdf-lib";
import fontkit from "@pdf-lib/fontkit";
import type { z } from "zod";
import fontData from "../assets/document-font.json";
import {
  documentContact,
  type documentSnapshot,
} from "../../../packages/domain/src/documents";
import {
  DocumentPdfLayout,
  pdfMoney,
  pdfQuantity,
} from "./document-pdf-layout";
import { base64Bytes } from "./document-records";
import { fail } from "./http-error";

export type DocumentPdfMetadata = {
  documentId: string;
  version: number;
  number: string | null;
  approvedAt: string | null;
  recordHash: string;
};
export type DocumentPdfImages = {
  logo: Uint8Array | null;
  photos: { id: string; bytes: Uint8Array }[];
};
const fontBytes = base64Bytes(fontData);
const titles = {
  estimate: "Estimate",
  quote: "Quotation",
  invoice: "Invoice",
  credit_note: "Credit note",
};

export async function renderDocumentPdf(
  snapshot: z.infer<typeof documentSnapshot>,
  meta: DocumentPdfMetadata,
  images: DocumentPdfImages,
) {
  const pdf = await PDFDocument.create();
  pdf.registerFontkit(fontkit);
  const font = await pdf.embedFont(fontBytes, { subset: true });
  const supported = new Set(font.getCharacterSet());
  const check = (value: unknown): void => {
    if (typeof value === "string") {
      for (const c of value) {
        if (!/\s/.test(c) && !supported.has(c.codePointAt(0) ?? -1)) {
          fail(
            400,
            "A character is not supported in the PDF font. Remove emoji or unsupported characters before approving",
          );
        }
      }
    } else if (Array.isArray(value)) {
      for (const item of value) {
        check(item);
      }
    } else if (value && typeof value === "object") {
      for (const item of Object.values(value)) {
        check(item);
      }
    }
  };
  check(snapshot);
  const spec = snapshot.template.spec;
  const accents = {
    ink: rgb(0.08, 0.09, 0.09),
    forest: rgb(0.12, 0.29, 0.23),
    blue: rgb(0.12, 0.24, 0.38),
  };
  const layout = new DocumentPdfLayout(
    pdf,
    font,
    accents[spec.accent],
    spec.layout === "compact",
  );
  const logo = images.logo ? await pdf.embedJpg(images.logo) : null;
  header(layout, snapshot, meta, logo);
  layout.heading("Bill to");
  layout.paragraph(snapshot.customer.name, { size: 12 });
  layout.paragraph(snapshot.customer.address || "Address not provided");
  if (snapshot.customer.vatNumber) {
    layout.paragraph("Customer VAT: " + snapshot.customer.vatNumber, {
      color: layout.muted,
    });
  }
  layout.heading(snapshot.jobTitle);
  if (snapshot.jobSite) {
    layout.paragraph(snapshot.jobSite, { color: layout.muted });
  }
  if (snapshot.workDescription) {
    layout.y -= 10;
    layout.paragraph(snapshot.workDescription);
  }
  lineItems(layout, snapshot);
  totals(layout, snapshot);
  if (spec.bankPosition === "after_totals") {
    payment(layout, snapshot, false);
  }
  if (snapshot.photos.length) {
    await photos(layout, snapshot, images);
  }
  if (snapshot.attachments?.length) {
    layout.heading("Supporting files");
    for (const file of snapshot.attachments) {
      layout.paragraph(file.name);
    }
  }
  if (snapshot.notes) {
    layout.heading("Notes and terms");
    layout.paragraph(snapshot.notes);
  }
  if (snapshot.sourceNumber) {
    layout.heading("Reference");
    layout.paragraph(snapshot.sourceNumber);
  }
  if (spec.footer) {
    layout.y -= 18;
    layout.paragraph(spec.footer, { size: 9, color: layout.muted });
  }
  if (meta.approvedAt) {
    layout.y -= 16;
    layout.paragraph(
      "Approved " + meta.approvedAt.replace("T", " ").slice(0, 19) + " UTC",
      { size: 8, color: layout.muted },
    );
  }
  if (spec.bankPosition === "footer") {
    payment(layout, snapshot, true);
  }
  layout.footer(
    meta.documentId,
    meta.version,
    meta.recordHash,
    meta.number === null,
  );
  pdf.setTitle(`${titles[snapshot.kind]} ${meta.number ?? "Draft"}`);
  pdf.setAuthor(snapshot.seller.legalName);
  pdf.setCreator("Margaret");
  pdf.setProducer("Margaret");
  pdf.setCreationDate(
    new Date(meta.approvedAt ?? snapshot.issueDate + "T00:00:00Z"),
  );
  pdf.setModificationDate(
    new Date(meta.approvedAt ?? snapshot.issueDate + "T00:00:00Z"),
  );
  const bytes = await pdf.save();
  if (bytes.byteLength > 1250000) {
    fail(400, "The PDF is too large. Remove a photo or shorten the document");
  }
  return bytes;
}
function header(
  l: DocumentPdfLayout,
  s: z.infer<typeof documentSnapshot>,
  meta: DocumentPdfMetadata,
  logo: PDFImage | null,
) {
  const spec = s.template.spec;
  if (logo) {
    const size = logo.scaleToFit(spec.logoWidth, 80);
    const x =
      spec.logoPosition === "left"
        ? l.margin
        : spec.logoPosition === "center"
          ? (l.width - size.width) / 2
          : l.width - l.margin - size.width;
    l.page.drawImage(logo, {
      x,
      y: l.y - size.height,
      width: size.width,
      height: size.height,
    });
    l.y -= size.height + 26;
  }
  const nameSize = spec.layout === "letterhead" ? 24 : 19;
  const contact = documentContact(s.seller);
  const sellerHeight =
    l.wrap(s.seller.legalName || "Your business", 255, nameSize).length *
      nameSize *
      1.5 +
    6 +
    l.wrap(s.seller.address || "Business address not configured", 255, 9)
      .length *
      13.5 +
    (contact ? l.wrap(contact, 255, 9).length * 13.5 : 0) +
    (s.seller.vatStatus === "registered"
      ? l.wrap("VAT: " + s.seller.vatNumber, 255, 9).length * 13.5
      : 0);
  if (sellerHeight > l.y - 110) {
    fail(
      400,
      "Business details are too long for the PDF header. Shorten the name, address or contact details",
    );
  }
  const top = l.y;
  l.paragraph(s.seller.legalName || "Your business", {
    size: spec.layout === "letterhead" ? 24 : 19,
    width: 255,
  });
  l.y -= 6;
  l.paragraph(s.seller.address || "Business address not configured", {
    width: 255,
    size: 9,
  });
  if (contact) {
    l.paragraph(contact, { width: 255, size: 9 });
  }
  if (s.seller.vatStatus === "registered") {
    l.paragraph("VAT: " + s.seller.vatNumber, { width: 255, size: 9 });
  }
  const leftEnd = l.y;
  l.at(
    titles[s.kind],
    330,
    top,
    spec.layout === "letterhead" ? 20 : 25,
    l.accent,
  );
  l.at(meta.number ?? "DRAFT - NOT ISSUED", 330, top - 25, 10, l.muted);
  l.at("Issued: " + s.issueDate, 330, top - 44, 9);
  if (s.supplyDate) {
    l.at("Supplied: " + s.supplyDate, 330, top - 60, 9);
  }
  if (s.dueDate) {
    l.at("Due: " + s.dueDate, 330, top - 76, 9);
  }
  let rightEnd = top - 95;
  if (spec.bankPosition === "header_right" && s.seller.paymentDetails) {
    const lines = l.wrap(s.seller.paymentDetails, 215, 9);
    if (lines.length > 32) {
      fail(
        400,
        "Payment details are too long for the header. Choose payment details after totals or in the footer",
      );
    }
    l.at("Payment details", 330, rightEnd, 10, l.accent);
    rightEnd -= 18;
    for (const line of lines) {
      l.at(line, 330, rightEnd, 9);
      rightEnd -= 13;
    }
  }
  l.y = Math.min(leftEnd, rightEnd) - 10;
  l.rule();
  l.y -= 8;
}
function tableHeader(l: DocumentPdfLayout, continued = false) {
  l.ensure(42);
  l.y -= 18;
  for (const [label, x] of [
    [continued ? "Description (continued)" : "Description", 48],
    ["Qty", 299],
    ["Unit ex VAT", 347],
    ["VAT", 430],
    ["Net", 503],
  ] as const) {
    l.at(label, x, l.y, 8, l.muted);
  }
  l.y -= 12;
  l.rule();
  l.y -= 20;
}
function lineItems(l: DocumentPdfLayout, s: z.infer<typeof documentSnapshot>) {
  tableHeader(l);
  for (const line of s.lines) {
    const words = l.wrap(line.description, 232, 10),
      padding = l.compact ? 10 : 18,
      height = Math.max(32, words.length * 15 + padding),
      pageSpace = l.height - l.margin - 50 - 76;
    // Keep ordinary rows together. Oversized descriptions flow across pages.
    if (l.y - height < 76 && height <= pageSpace) {
      l.newPage();
      tableHeader(l);
    }
    let offset = 0;
    while (offset < words.length) {
      const capacity = Math.floor((l.y - 76 - padding) / 15);
      if (capacity < 1 || l.y - 32 < 76) {
        l.newPage();
        tableHeader(l, offset > 0);
        continue;
      }
      const chunk = words.slice(offset, offset + capacity);
      for (const [index, word] of chunk.entries()) {
        l.at(word, 48, l.y - index * 15, 10);
      }
      // Amounts belong to the item once, even when its description spans pages.
      if (offset === 0) {
        l.right(pdfQuantity(line.quantityMilli), 325, l.y, 9);
        l.right(pdfMoney(line.unitMinor, s.currency), 410, l.y, 9);
        l.right((line.taxBps / 100).toString() + "%", 463, l.y, 8);
        fittedAmount(
          l,
          pdfMoney(line.net, s.currency),
          l.width - l.margin,
          l.y,
          76,
          9,
        );
      }
      offset += chunk.length;
      l.y -= Math.max(32, chunk.length * 15 + padding);
      if (offset < words.length) {
        l.newPage();
        tableHeader(l, true);
      }
    }
    l.rule();
    l.y -= 18;
  }
}
function totals(l: DocumentPdfLayout, s: z.infer<typeof documentSnapshot>) {
  const rates = new Map<number, { net: number; tax: number }>();
  for (const line of s.lines) {
    const row = rates.get(line.taxBps) ?? { net: 0, tax: 0 };
    row.net += line.net;
    row.tax += line.tax;
    rates.set(line.taxBps, row);
  }
  l.ensure(85);
  l.y -= 12;
  l.at("Subtotal", 330, l.y, 10);
  l.right(pdfMoney(s.net, s.currency), l.width - l.margin, l.y);
  l.y -= 22;
  if (s.seller.vatStatus === "registered") {
    for (const [rate, amount] of rates) {
      l.ensure(35);
      l.at("VAT " + rate / 100 + "%", 330, l.y, 9);
      l.right(pdfMoney(amount.tax, s.currency), l.width - l.margin, l.y, 9);
      l.y -= 19;
    }
  } else {
    l.at("VAT not charged", 330, l.y, 9, l.muted);
    l.y -= 19;
  }
  l.ensure(55);
  l.y -= 6;
  l.at(
    s.kind === "credit_note" ? "Credit total" : "Total",
    330,
    l.y,
    14,
    l.accent,
  );
  fittedAmount(
    l,
    pdfMoney(s.total, s.currency),
    l.width - l.margin,
    l.y,
    150,
    16,
  );
  l.y -= 28;
}
function payment(
  l: DocumentPdfLayout,
  s: z.infer<typeof documentSnapshot>,
  footer: boolean,
) {
  if (!s.seller.paymentDetails) {
    return;
  }
  const lines = l.wrap(s.seller.paymentDetails, l.contentWidth, 9),
    height = 48 + lines.length * 13.5;
  const pageSpace = l.height - l.margin - 76;
  l.ensure(Math.min(height, pageSpace));
  if (footer && height <= pageSpace) {
    l.y = Math.min(l.y, 80 + height);
  }
  l.heading("Payment details");
  l.paragraph(s.seller.paymentDetails, { size: 9 });
}
async function photos(
  l: DocumentPdfLayout,
  s: z.infer<typeof documentSnapshot>,
  input: DocumentPdfImages,
) {
  const columns = s.template.spec.photoLayout === "grid" ? 2 : 1;
  const width = (l.contentWidth - (columns - 1) * 16) / columns;
  for (let index = 0; index < s.photos.length; index += columns) {
    const row = [];
    for (let column = 0; column < columns; column++) {
      const photo = s.photos[index + column];
      if (!photo) {
        continue;
      }
      const file =
        input.photos.find((image) => image.id === photo.id) ??
        fail(409, "A document photo is missing");
      const image = await l.pdf.embedJpg(file.bytes),
        size = image.scaleToFit(width, columns === 1 ? 300 : 190);
      const caption = photo.caption ? l.wrap(photo.caption, width, 9) : [];
      row.push({ image, size, caption, x: l.margin + column * (width + 16) });
    }
    const height = Math.max(
      ...row.map((item) => item.size.height + item.caption.length * 13 + 24),
    );
    l.ensure(height + (index === 0 ? 45 : 0));
    if (index === 0) {
      l.heading("Work photos");
    }
    const top = l.y;
    for (const item of row) {
      l.page.drawImage(item.image, {
        x: item.x,
        y: top - item.size.height,
        width: item.size.width,
        height: item.size.height,
      });
      let y = top - item.size.height - 17;
      for (const line of item.caption) {
        l.at(line, item.x, y, 9, l.muted);
        y -= 13;
      }
    }
    l.y -= height;
  }
}

function fittedAmount(
  l: DocumentPdfLayout,
  text: string,
  right: number,
  y: number,
  width: number,
  preferred: number,
) {
  let size = preferred;
  while (size > 7 && l.font.widthOfTextAtSize(text, size) > width) {
    size -= 0.5;
  }
  if (l.font.widthOfTextAtSize(text, size) > width) {
    fail(400, "Amount too large for this PDF layout");
  }
  l.right(text, right, y, size, l.accent);
}
