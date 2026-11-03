export const spokenJobConfirmation =
  "For a requested new job, briefly read back the customer, work, site and any planned time. Once the live caller confirms that exact job, use prepare_job with spokenConfirmation true: the app saves it in the background. An Eircode confirmation alone is not job confirmation. If confirmation is missing, ask first, or use false for manual review. Wait for saved before preparing the requested document. ";
export const reviewPDFTool = {
  type: "function",
  name: "finish_pdf_review",
  strict: true,
  description:
    "Close only the visible draft PDF when the live caller says it looks right. Use the reviewKey from the displayed PDF result. Set keepLayout true for an affirmative answer to the combined question about the PDF and retaining its layout. For a PDF-only question use false. Never approves or sends a document.",
  parameters: {
    type: "object",
    additionalProperties: false,
    properties: {
      reviewKey: { type: "string" },
      keepLayout: { type: "boolean" },
    },
    required: ["reviewKey", "keepLayout"],
  },
};

export const reviseDraftTool = {
  type: "function",
  name: "revise_draft_line",
  strict: true,
  description:
    "Edit one line of the currently displayed unapproved draft, only on a direct caller request. Keep unchanged fields null. Use the current reviewKey. A changed unit price must be explicitly before VAT. Never calculate amounts or choose tax.",
  parameters: {
    type: "object",
    additionalProperties: false,
    properties: {
      reviewKey: { type: "string", maxLength: 128 },
      lineNumber: { type: "integer", minimum: 1, maximum: 20 },
      description: { type: ["string", "null"], maxLength: 500 },
      quantity: { type: ["string", "null"], maxLength: 12 },
      unitPrice: { type: ["string", "null"], maxLength: 12 },
    },
    required: [
      "reviewKey",
      "lineNumber",
      "description",
      "quantity",
      "unitPrice",
    ],
  },
};

export const reviseDraftWithVAT = {
  ...reviseDraftTool,
  parameters: {
    ...reviseDraftTool.parameters,
    properties: {
      ...reviseDraftTool.parameters.properties,
      requiresVat: {
        type: "boolean",
        description:
          "True for an explicit request to add VAT to this line, including plus VAT.",
      },
    },
    required: [...reviseDraftTool.parameters.required, "requiresVat"],
  },
};
