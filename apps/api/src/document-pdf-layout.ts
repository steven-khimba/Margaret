import type { PDFDocument, PDFFont, PDFPage } from "pdf-lib";
import { rgb, type RGB } from "pdf-lib";
import { fail } from "./http-error";

export class DocumentPdfLayout {
  readonly width = 595.28;
  readonly height = 841.89;
  readonly margin = 48;
  readonly contentWidth = this.width - this.margin * 2;
  page: PDFPage;
  y = this.height - this.margin;
  readonly ink = rgb(0.08, 0.09, 0.09);
  readonly muted = rgb(0.36, 0.39, 0.4);
  constructor(
    readonly pdf: PDFDocument,
    readonly font: PDFFont,
    readonly accent: RGB,
    readonly compact: boolean,
  ) {
    this.page = pdf.addPage([this.width, this.height]);
  }
  newPage() {
    if (this.pdf.getPageCount() >= 24) {
      fail(400, "Shorten the document to fit within 24 PDF pages");
    }
    this.page = this.pdf.addPage([this.width, this.height]);
    this.y = this.height - this.margin;
  }
  ensure(height: number) {
    if (height > this.height - this.margin - 76) {
      fail(
        400,
        "A document section is too tall for a PDF page. Shorten its content before approving",
      );
    }
    if (this.y - height < 76) {
      this.newPage();
    }
  }
  wrap(text: string, width = this.contentWidth, size = 10): string[] {
    const result: string[] = [];
    for (const paragraph of text
      .replaceAll("\t", " ")
      .replaceAll("\r", "")
      .split("\n")) {
      let line = "";
      for (const word of paragraph.split(/\s+/).filter(Boolean)) {
        const candidate = line ? line + " " + word : word;
        if (this.font.widthOfTextAtSize(candidate, size) <= width) {
          line = candidate;
          continue;
        }
        if (line) {
          result.push(line);
          line = "";
        }
        for (const character of word) {
          if (
            line &&
            this.font.widthOfTextAtSize(line + character, size) > width
          ) {
            result.push(line);
            line = "";
          }
          line += character;
        }
      }
      result.push(line);
    }
    return result;
  }
  at(text: string, x: number, y: number, size = 10, color = this.ink) {
    this.page.drawText(text, { x, y, size, font: this.font, color });
  }
  right(text: string, right: number, y: number, size = 10, color = this.ink) {
    this.at(
      text,
      right - this.font.widthOfTextAtSize(text, size),
      y,
      size,
      color,
    );
  }
  paragraph(
    text: string,
    options: { size?: number; color?: RGB; width?: number; x?: number } = {},
  ) {
    const size = options.size ?? 10,
      leading = size * 1.5;
    for (const line of this.wrap(
      text,
      options.width ?? this.contentWidth,
      size,
    )) {
      this.ensure(leading);
      this.at(
        line,
        options.x ?? this.margin,
        this.y,
        size,
        options.color ?? this.ink,
      );
      this.y -= leading;
    }
  }
  heading(text: string) {
    this.ensure(45);
    this.y -= 18;
    this.paragraph(text, { size: 13, color: this.accent });
    this.y -= 3.5;
  }
  rule() {
    this.page.drawLine({
      start: { x: this.margin, y: this.y },
      end: { x: this.width - this.margin, y: this.y },
      thickness: 0.5,
      color: rgb(0.82, 0.84, 0.84),
    });
  }
  footer(documentId: string, version: number, hash: string, draft: boolean) {
    const pages = this.pdf.getPages();
    for (let index = 0; index < pages.length; index++) {
      const page = pages[index];
      if (!page) {
        continue;
      }
      const previous = this.page;
      this.page = page;
      this.at(
        `${draft ? "DRAFT - NOT ISSUED" : "APPROVED COPY"} | ${documentId} | v${version}`,
        this.margin,
        48,
        7,
        this.muted,
      );
      this.at(`Record SHA-256: ${hash}`, this.margin, 35, 6.2, this.muted);
      this.right(
        `${index + 1} / ${pages.length}`,
        this.width - this.margin,
        48,
        7,
        this.muted,
      );
      this.page = previous;
    }
  }
}
export function pdfMoney(minor: number, currency: string) {
  const symbol = currency === "EUR" ? "€" : "£";
  const whole = Math.floor(minor / 100)
    .toString()
    .replace(/\B(?=(\d{3})+(?!\d))/g, ",");
  return symbol + whole + "." + (minor % 100).toString().padStart(2, "0");
}
export function pdfQuantity(milli: number) {
  return (
    Math.floor(milli / 1000) +
    (milli % 1000
      ? "." + (milli % 1000).toString().padStart(3, "0").replace(/0+$/, "")
      : "")
  );
}
