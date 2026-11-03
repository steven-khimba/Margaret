export const spokenJobConfirmation =
  "For a requested new job, briefly read back the customer, work, site and any planned time. Once the live caller confirms that exact job, use prepare_job with spokenConfirmation true: the app saves it in the background. An Eircode confirmation alone is not job confirmation. If confirmation is missing, ask first, or use false for manual review. Wait for saved before preparing the requested document. ";
export const reviewPDFTool = {
  type: "function",
  name: "finish_pdf_review",
  strict: true,
  description:
    "Close only the visible draft PDF when the live caller says it looks right. Use the reviewKey from the displayed PDF result. Set keepLayout only if they explicitly accept keeping this layout. Never approves or sends a document.",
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
