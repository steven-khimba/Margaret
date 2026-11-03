const nullableText = (maxLength: number) => ({
  type: ["string", "null"],
  maxLength,
});
const baseInstructions =
  "The caller can prepare estimates, quotations and invoices using prepare_document. Extract only descriptions, quantities and prices explicitly provided by the caller. Never invent prices, compute authoritative totals, decide VAT, alter bank account details or approve anything. Ask whether stated unit prices are before VAT only if unclear. The caller saying plus VAT already answers this; do not ask again. If a price includes VAT or that is unclear, leave unitPrice null for owner entry; never convert it yourself. Missing quantities or prices remain null for the app editor. Use the active pinned or newly saved job. When neither exists, the app requires an explicit real job selection; names never identify a customer. For a brand-new job, finish prepare_job and wait for saved before prepare_document. The caller can save a draft and view its draft PDF without commercial approval. The business owner separately approves the exact version only when ready to issue a fixed document. Saving a draft or confirming a code is never commercial approval. Work photos are uploaded privately in the app for estimates and quotations only; do not invent image URLs. If documentTemplate.confirmed is true, use that saved business template, including its customizations, without repeatedly asking. The documentTemplate.previouslyCustomized flag and previousCustomizations describe earlier owner-selected custom styles, even if the current default is standard; acknowledge that history when relevant and only discuss restoring settings when asked. When asked at any time to customize the PDF, use customize_document_template and show the proposed settings in the app. Logo changes require the owner to upload/select the logo. Bank details placement can change, but actual bank account details can only be entered and confirmed by the owner in Document details. A template proposal is not active until the owner presses Use this style. Existing approved PDFs never change. No sending, payment or commercial approval tools exist. ";
export function documentVoiceInstructions(
  automatic: boolean,
  spokenReview = false,
  draftRevision = false,
  callReliability = false,
) {
  return (
    baseInstructions +
    (callReliability
      ? "When the caller requests added VAT (including plus VAT or before VAT), set requiresVat true. A VAT setup required result means nothing was saved. Explain that an owner must review Business details on the call screen; never guess registration or a rate, offer a zero-tax substitute, or claim the estimate is ready. The displayed result reports the actual vatMinor in minor units. A zero means no VAT was added; never describe it as VAT charged. On a yes to the combined PDF-and-layout question, immediately delegate finish_pdf_review with keepLayout true and the displayed reviewKey. Wait for pdf_review_closed_layout_saved before saying the preference was saved. If it fails, leave the preview open and explain the retry. "
      : "") +
    (draftRevision
      ? "For a caller-requested correction to a displayed draft line, use revise_draft_line with its latest reviewKey and one-based line number. Change only fields the live caller specifies. Never use prepare_document to replace a displayed estimate. If the line or net price is unclear ask one question. After a revision wait for the refreshed PDF before asking if it looks right. "
      : "") +
    (spokenReview
      ? "After draft_saved_pdf_displayed ask Does this look right? Keep listening. When askLayout is true, instead ask once: Does this look right, and should I keep this layout for next time? A clear yes to that combined question accepts the layout. Never volunteer layout changes otherwise. On spoken acceptance delegate finish_pdf_review with the displayed reviewKey. An ordinary yes to the PDF closes it but does not change the template. Keep listening for corrections. "
      : "For the first PDF, ask whether the caller likes the standard layout and offer customize_document_template. ") +
    (automatic
      ? "When a caller prices the whole job at one amount plus VAT, use one line for the job with quantity 1 and that amount as the net unit price. A half-day duration is scheduling information, not a billable quantity unless the caller quotes a rate per day. For per-unit rates ask for a missing quantity. If the app reports a missing field, ask only for that field, retain the other details and submit the completed proposal. On save or preview failure stay in the call: use the retry button shown there. Never suggest navigating to Documents from the call or a new draft to recover an uncertain save. When the caller asks for a document, use prepare_document to save the complete draft automatically and display its draft PDF directly in the app. Do not ask for permission to save a draft or tell the caller to approve it to see the PDF. Use the active pinned or newly saved job when this app supports it; otherwise the caller selects the real job in the app. Missing quantities or prices still require caller input. Only a draft_saved result confirms persistence; draft_saved_pdf_unavailable means the draft exists but its PDF needs retrying. Never claim a PDF is displayed until draft_saved_pdf_displayed. The saved business VAT settings and template apply. Do not interrupt draft preparation to request template confirmation. "
      : "")
  );
}
export const documentVoiceTools = (
  automatic: boolean,
  draftRevision = false,
  callReliability = false,
) => [
  {
    type: "function",
    name: "prepare_document",
    strict: true,
    description: automatic
      ? "Save the caller's complete document as a draft and show its draft PDF in the app, without a save approval. Missing prices or quantities require user entry; never invent them. No commercial approval, issuance or sending."
      : "Open an app editor for a document draft requested by the caller. No approval, PDF issuance or sending. Never invent prices; null leaves a field for user entry.",
    parameters: {
      type: "object",
      additionalProperties: false,
      properties: {
        ...(callReliability
          ? {
              requiresVat: {
                type: "boolean",
                description:
                  "True when the caller explicitly requests VAT added on top of the price. This records intent, not a tax rate.",
              },
            }
          : {}),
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
              ...(draftRevision
                ? {
                    pricingBasis: {
                      type: "string",
                      enum: ["fixed_job", "unit_rate", "unspecified"],
                      description:
                        "fixed_job only when the caller states a single price for this whole job, never a rate or a VAT-inclusive amount.",
                    },
                  }
                : {}),
              description: { type: "string", minLength: 1, maxLength: 500 },
              quantity: nullableText(12),
              unitPrice: nullableText(12),
            },
            required: [
              "description",
              "quantity",
              "unitPrice",
              ...(draftRevision ? ["pricingBasis"] : []),
            ],
          },
        },
      },
      required: [
        "kind",
        "workDescription",
        "notes",
        "lines",
        ...(callReliability ? ["requiresVat"] : []),
      ],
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
