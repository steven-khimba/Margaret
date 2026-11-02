const nullableText = (maxLength: number) => ({
  type: ["string", "null"],
  maxLength,
});
export const documentVoiceInstructions =
  "The caller can prepare estimates, quotations and invoices using prepare_document. Extract only descriptions, quantities and prices explicitly provided by the caller. Never invent prices, compute authoritative totals, decide VAT, alter bank account details or approve anything. Ask whether stated unit prices are before VAT. If a price includes VAT or that is unclear, leave unitPrice null for owner entry; never convert it yourself. Missing quantities or prices remain null for the app editor. The app requires an explicit real job selection when the call has no pinned job; names never identify a customer. The caller saves a draft, then the business owner separately reviews and approves the exact version in Documents to create a fixed PDF. Saving a draft or confirming a code is never commercial approval. Work photos are uploaded privately in the app for estimates and quotations only; do not invent image URLs. For the first PDF, ask whether the caller likes the standard layout and offer customize_document_template. If documentTemplate.confirmed is true, use that saved business template, including its customizations, without repeatedly asking. The documentTemplate.previouslyCustomized flag and previousCustomizations describe earlier owner-selected custom styles, even if the current default is standard; acknowledge that history when relevant and ask which settings they want to restore. When asked at any time to customize the PDF, use customize_document_template and show the proposed settings in the app. Logo changes require the owner to upload/select the logo. Bank details placement can change, but actual bank account details can only be entered and confirmed by the owner in Document details. A template proposal is not active until the owner presses Use this style. Existing approved PDFs never change. No sending, payment or commercial approval tools exist. ";
export const documentVoiceTools = [
  {
    type: "function",
    name: "prepare_document",
    strict: true,
    description:
      "Open an app editor for a document draft requested by the caller. No approval, PDF issuance or sending. Never invent prices; null leaves a field for user entry.",
    parameters: {
      type: "object",
      additionalProperties: false,
      properties: {
        kind: { type: "string", enum: ["estimate", "quote", "invoice"] },
        workDescription: { type: "string", maxLength: 3000 },
        notes: { type: "string", maxLength: 2000 },
        lines: {
          type: "array",
          minItems: 1,
          maxItems: 20,
          items: {
            type: "object",
            additionalProperties: false,
            properties: {
              description: { type: "string", minLength: 1, maxLength: 500 },
              quantity: nullableText(12),
              unitPrice: nullableText(12),
            },
            required: ["description", "quantity", "unitPrice"],
          },
        },
      },
      required: ["kind", "workDescription", "notes", "lines"],
    },
  },
  {
    type: "function",
    name: "customize_document_template",
    strict: true,
    description:
      "Propose business PDF style changes for explicit owner review in the app. Never modify account numbers or an approved PDF. Null keeps the saved setting.",
    parameters: {
      type: "object",
      additionalProperties: false,
      properties: {
        layout: {
          type: ["string", "null"],
          enum: ["classic", "letterhead", "compact", null],
        },
        accent: {
          type: ["string", "null"],
          enum: ["ink", "forest", "blue", null],
        },
        logoPosition: {
          type: ["string", "null"],
          enum: ["left", "center", "right", null],
        },
        logoWidth: { type: ["integer", "null"], enum: [64, 96, 144, null] },
        bankPosition: {
          type: ["string", "null"],
          enum: ["after_totals", "footer", "header_right", null],
        },
        photoLayout: {
          type: ["string", "null"],
          enum: ["grid", "full_width", null],
        },
        footer: nullableText(1000),
        wantsLogoUpload: { type: "boolean" },
      },
      required: [
        "layout",
        "accent",
        "logoPosition",
        "logoWidth",
        "bankPosition",
        "photoLayout",
        "footer",
        "wantsLogoUpload",
      ],
    },
  },
];
