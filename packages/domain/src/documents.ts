import { z } from "zod";
import { noteFile } from "./note-attachments";
import { templateSnapshot } from "./document-templates";

const text = (max: number) =>
  z
    .string()
    .trim()
    .max(max)
    .refine(
      (value) =>
        Array.from(value).every((c) => {
          const code = c.charCodeAt(0);
          return (code >= 32 && code !== 127) || [9, 10, 13].includes(code);
        }),
      "Remove control characters",
    );
export const documentKind = z.enum([
  "estimate",
  "quote",
  "invoice",
  "credit_note",
]);
export const documentDate = z
  .string()
  .regex(/^20\d{2}-\d{2}-\d{2}$/)
  .refine((value) => {
    const date = new Date(value + "T00:00:00Z");
    return (
      Number.isFinite(date.getTime()) &&
      date.toISOString().slice(0, 10) === value
    );
  }, "Enter a valid date");
export const documentContext = z
  .object({
    jobId: z.string().min(1).max(200),
    customerId: z.string().min(1).max(200),
    contextVersion: z.number().int().positive(),
    jobVersion: z.number().int().positive(),
  })
  .strict();
export const documentProfile = z
  .object({
    version: z.number().int().nonnegative(),
    legalName: text(160),
    address: text(1000),
    contact: text(300),
    // Optional so parsing an issued legacy snapshot never changes its hash.
    displayEmail: text(254)
      .pipe(z.union([z.literal(""), z.email()]))
      .optional(),
    phone: text(80).optional(),
    terms: text(5000).optional(),
    vatStatus: z.enum(["unconfigured", "not_registered", "registered"]),
    vatNumber: text(40),
    defaultTaxBps: z.number().int().min(0).max(10000),
    paymentDetails: text(1500),
  })
  .strict()
  .refine((p) => p.vatStatus === "registered" || p.defaultTaxBps === 0, {
    message: "Only VAT-registered businesses can charge VAT",
    path: ["defaultTaxBps"],
  });
export function documentContact(profile: z.infer<typeof documentProfile>) {
  return [profile.displayEmail, profile.phone, profile.contact]
    .filter(Boolean)
    .join("\n");
}
export const documentLineInput = z
  .object({
    description: text(500).min(1),
    quantity: z.string().regex(/^\d{1,5}(?:\.\d{1,3})?$/),
    unitPrice: z.string().regex(/^\d{1,7}(?:\.\d{1,2})?$/),
    taxBps: z.number().int().min(0).max(10000).nullable(),
  })
  .strict();
export const documentAttachmentInput = z
  .object({ noteId: z.string().min(1).max(200), fileId: z.uuid() })
  .strict();
export const documentAttachment = noteFile
  .omit({ id: true })
  .extend({ noteId: z.string().min(1), fileId: z.uuid() })
  .strict();
export const documentWrite = z
  .object({
    operation: z.uuid(),
    sourceDocumentId: z.string().min(1).max(200).nullable(),
    kind: z.enum(["estimate", "quote", "invoice"]),
    context: documentContext,
    profileVersion: z.number().int().nonnegative(),
    issueDate: documentDate,
    supplyDate: documentDate.nullable(),
    dueDate: documentDate.nullable(),
    billToAddress: text(1000),
    customerVatNumber: text(40),
    workDescription: text(5000),
    notes: text(5000),
    lines: z.array(documentLineInput).min(1).max(50),
    photos: z
      .array(
        z
          .object({ id: z.string().min(1).max(200), caption: text(300) })
          .strict(),
      )
      .max(6),
    attachments: z.array(documentAttachmentInput).max(5).optional(),
    templateId: z.string().min(1).max(200).nullable(),
  })
  .strict()
  .refine((d) => d.dueDate === null || d.dueDate >= d.issueDate, {
    message: "Due date cannot precede issue date",
    path: ["dueDate"],
  })
  .refine((d) => d.kind !== "invoice" || d.photos.length === 0, {
    message: "Work photos belong on estimates and quotations",
    path: ["photos"],
  })
  .refine((d) => new Set(d.photos.map((p) => p.id)).size === d.photos.length, {
    message: "Choose each photo once",
    path: ["photos"],
  });
export const documentLine = z
  .object({
    description: text(500).min(1),
    quantityMilli: z.number().int().positive().max(10000000),
    unitMinor: z.number().int().nonnegative().max(100000000),
    taxBps: z.number().int().min(0).max(10000),
    net: z.number().int().nonnegative().safe(),
    tax: z.number().int().nonnegative().safe(),
  })
  .strict();
export const documentPhoto = z
  .object({
    id: z.string(),
    hash: z.string().length(64),
    caption: text(300),
    width: z.number().int().positive(),
    height: z.number().int().positive(),
  })
  .strict();
export const documentSnapshot = z
  .object({
    kind: documentKind,
    context: documentContext,
    seller: documentProfile,
    customer: z
      .object({
        id: z.string(),
        version: z.number().int().positive(),
        name: text(160),
        address: text(1000),
        vatNumber: text(40),
      })
      .strict(),
    jobTitle: text(200),
    jobSite: text(1000),
    currency: z.enum(["EUR", "GBP"]),
    country: z.enum(["IE", "GB"]),
    issueDate: documentDate,
    supplyDate: documentDate.nullable(),
    dueDate: documentDate.nullable(),
    workDescription: text(5000),
    notes: text(5000),
    lines: z.array(documentLine).min(1).max(50),
    photos: z.array(documentPhoto).max(6),
    attachments: z.array(documentAttachment).max(5).optional(),
    template: templateSnapshot,
    net: z.number().int().nonnegative().safe(),
    tax: z.number().int().nonnegative().safe(),
    total: z.number().int().nonnegative().safe(),
    sourceDocumentId: z.string().nullable(),
    sourceNumber: z.string().nullable(),
  })
  .strict();
export const commercialDocument = z
  .object({
    id: z.string(),
    version: z.number().int().positive(),
    status: z.enum(["draft", "approved"]),
    contentHash: z.string().length(64),
    snapshot: documentSnapshot,
    createdAt: z.string(),
    number: z.string().nullable(),
    approvedAt: z.string().nullable(),
    approvedBy: z.string().nullable(),
    pdfHash: z.string().length(64).nullable(),
    templateConfirmed: z.boolean(),
    credited: z.boolean(),
  })
  .strict();
export function decimalInteger(value: string, places: number): number {
  if (
    ![2, 3].includes(places) ||
    !new RegExp(`^\\d{1,7}(?:\\.\\d{1,${places}})?$`).test(value)
  ) {
    throw new Error(
      "Use digits and a decimal point, without currency symbols or separators",
    );
  }
  const [whole = "", fraction = ""] = value.split(".");
  const result = Number(whole + fraction.padEnd(places, "0"));
  if (!Number.isSafeInteger(result)) {
    throw new Error("Amount exceeds supported precision");
  }
  return result;
}
export function calculateDocumentLines(
  inputs: z.infer<typeof documentLineInput>[],
  defaultTaxBps: number,
) {
  let net = 0n,
    tax = 0n;
  const lines = inputs.map((input) => {
    const quantity = decimalInteger(input.quantity, 3),
      unit = decimalInteger(input.unitPrice, 2);
    const rate = input.taxBps ?? defaultTaxBps;
    const lineNet = (BigInt(quantity) * BigInt(unit) + 500n) / 1000n;
    const lineTax = (lineNet * BigInt(rate) + 5000n) / 10000n;
    const line = documentLine.parse({
      description: input.description,
      quantityMilli: quantity,
      unitMinor: unit,
      taxBps: rate,
      net: Number(lineNet),
      tax: Number(lineTax),
    });
    net += lineNet;
    tax += lineTax;
    return line;
  });
  if (net + tax > BigInt(Number.MAX_SAFE_INTEGER)) {
    throw new Error("Document total exceeds supported precision");
  }
  return {
    lines,
    net: Number(net),
    tax: Number(tax),
    total: Number(net + tax),
  };
}
