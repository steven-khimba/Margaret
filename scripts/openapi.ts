import { forgetMemoriesInput } from "../apps/api/src/forget-memories";
import { addJobArchivePaths } from "./openapi-job-archive";
import { voiceNoteSubmission } from "../packages/domain/src/notes";
import { createOpenAPIPaths } from "./openapi-builder";
import {
  googleAttemptInput,
  googleConnectInput,
} from "../apps/api/src/google-oauth";
import {
  documentWrite,
  documentProfile,
} from "../packages/domain/src/documents";
import { customizationInput } from "../apps/api/src/document-settings";
import { approvalInput, creditInput } from "../apps/api/src/document-approval";
import { documentEdit } from "../apps/api/src/document-drafts";
import { weatherRequest } from "../packages/domain/src/weather";
import { weatherArtworkRequest } from "../packages/domain/src/weather-artwork";
import { ScheduleInput } from "../packages/domain/src/schedule";
import {
  CustomerInput,
  CustomerUpdate,
} from "../packages/domain/src/customers";
import { JobAddressInput } from "../packages/domain/src/address";
import {
  assistantInput,
  memoryInput,
  reviewInput,
  draftInput,
  boundLearningContext,
} from "../packages/domain/src/learning";
import { required } from "../packages/domain/src/required";
import { writeFile, readFile } from "node:fs/promises";
import { z } from "zod";
import {
  JobInput,
  QuoteSubmission,
  NoteInput,
} from "../packages/domain/src/index";
const { paths, route } = createOpenAPIPaths();
route("/api/businesses", "get", "List business memberships");
route(
  "/api/businesses",
  "post",
  "Create the user’s owned business",
  z.toJSONSchema(z.object({ name: z.string(), country: z.enum(["IE", "GB"]) })),
);
route("/api/bootstrap", "get", "Load the current business workspace");
route("/api/jobs", "post", "Create an enquiry", z.toJSONSchema(JobInput));
addJobArchivePaths({ paths, route });
route(
  "/api/weather/background",
  "post",
  "Render the shared weather background as a bounded PNG image",
  z.toJSONSchema(weatherArtworkRequest),
);
route(
  "/api/weather",
  "post",
  "Read a forecast for supplied coordinates and exact time",
  z.toJSONSchema(weatherRequest),
);
route(
  "/api/jobs/{id}/schedule",
  "patch",
  "Save or clear a job's planned time with customer and version binding",
  z.toJSONSchema(ScheduleInput),
);
route("/api/jobs/{id}", "get", "Read an authorised job");
route(
  "/api/jobs/{id}/notes/{noteId}/files/{fileId}",
  "get",
  "Download an attachment from an authorised current-context note",
);
route(
  "/api/jobs/{id}/address",
  "patch",
  "Update the selected job address with customer binding and optimistic concurrency",
  z.toJSONSchema(JobAddressInput),
);
route(
  "/api/jobs/{id}",
  "patch",
  "Advance job stage with optimistic concurrency",
  z.toJSONSchema(
    z.object({
      version: z.number().int(),
      status: z.enum([
        "enquiry",
        "visit_planned",
        "quoted",
        "accepted",
        "in_progress",
        "completed",
        "cancelled",
      ]),
    }),
  ),
);
route(
  "/api/jobs/{id}/notes",
  "post",
  "Save a site note bound to its selected customer and context version",
  z.toJSONSchema(
    NoteInput.required({ customerId: true, contextVersion: true }),
  ),
);
const jobRead = required(required(paths["/api/jobs/{id}"]).get);
jobRead.parameters = [
  ...(jobRead.parameters ?? []),
  {
    name: "customerId",
    in: "query",
    required: false,
    schema: { type: "string" },
  },
  {
    name: "contextVersion",
    in: "query",
    required: false,
    schema: { type: "integer", minimum: 1 },
  },
];
route(
  "/api/jobs/{id}/quotes",
  "post",
  "Propose a new quote version",
  z.toJSONSchema(QuoteSubmission),
);
for (const path of [
  "/api/jobs",
  "/api/jobs/{id}/notes",
  "/api/jobs/{id}/quotes",
]) {
  const post = required(required(paths[path]).post);
  post.parameters ??= [];
  post.parameters.push({
    name: "Idempotency-Key",
    in: "header",
    required: true,
    schema: { type: "string" },
  });
}
route(
  "/api/actions/{id}/approve",
  "post",
  "Approve an exact payload hash",
  z.toJSONSchema(z.object({ payloadHash: z.string().length(64) })),
);
route("/api/actions/{id}/reject", "post", "Reject a pending action");
route("/api/memories", "post", "Confirm a memory", z.toJSONSchema(memoryInput));
route("/api/memories/{id}", "delete", "Forget a memory");
route("/api/export", "get", "Export business data");
route("/api/audit", "get", "Read the audit trail");
route(
  "/api/assistant",
  "post",
  "Discuss business context without executing actions",
  z.toJSONSchema(assistantInput),
);
Object.assign(required(required(paths["/api/assistant"]).post), {
  parameters: [
    {
      name: "Idempotency-Key",
      in: "header",
      required: true,
      schema: { type: "string" },
    },
  ],
});
route(
  "/api/voice/jobs",
  "post",
  "Save explicitly confirmed voice job details with idempotent retry",
  z.toJSONSchema(
    z
      .object({
        operation: z.uuid(),
        confirmed: z.literal(true),
        job: JobInput.strict(),
      })
      .strict(),
  ),
);
route(
  "/api/voice/notes",
  "post",
  "Add, update or archive an explicitly reviewed note with exact context, version and idempotent retry",
  z.toJSONSchema(voiceNoteSubmission),
);
route("/api/voice", "get", "Check native voice availability for this business");
route(
  "/api/voice/sessions",
  "post",
  "Start a bounded native voice discussion; requires configured voice service",
  z.toJSONSchema(
    z
      .object({
        operation: z.uuid(),
        context: boundLearningContext.default({}),
        excludeLearning: z.boolean().default(false),
        addressLookup: z.boolean().default(false),
        weatherLookup: z.boolean().default(false),
        spokenEircode: z.boolean().default(false),
        codeCapture: z.boolean().default(false),
        commercialDocuments: z.boolean().default(false),
        noteManagement: z.boolean().default(false),
        endCall: z.boolean().default(false),
        automaticDocumentDrafts: z.boolean().default(false),
        sdp: z.string().startsWith("v=0").max(100000),
      })
      .strict(),
  ),
);
route(
  "/api/voice/sessions/{operation}/end",
  "post",
  "End the caller's voice session",
);
route("/api/gmail/messages", "get", "Read recent Gmail message metadata");
route(
  "/api/gmail/messages/{id}/import",
  "post",
  "Import a selected Gmail message as an enquiry",
);
route(
  "/api/connections/google",
  "get",
  "Read owner-only Gmail connection status and server availability",
);
route(
  "/api/connections/google/attempt",
  "delete",
  "Cancel this owner's pending iOS Gmail connection",
  z.toJSONSchema(googleAttemptInput),
);
route("/api/connections/google", "delete", "Remove stored Google credentials");
route(
  "/api/connections/google/connect",
  "post",
  "Start read-only Google OAuth (optional client: ios for system browser handoff)",
  z.toJSONSchema(googleConnectInput),
  false,
);
route(
  "/api/customers",
  "get",
  "List separate customer records in this business",
);
route(
  "/api/customers",
  "post",
  "Create a separate customer",
  z.toJSONSchema(CustomerInput),
);
route("/api/customers/{id}", "get", "Read a customer in this business");
route(
  "/api/customers/{id}",
  "patch",
  "Update customer contact details with version binding",
  z.toJSONSchema(CustomerUpdate),
);
route(
  "/api/jobs/{id}/customer",
  "post",
  "Link a job to a customer and invalidate its prior context",
  z.toJSONSchema(
    z
      .object({
        customerId: z.string().min(1),
        version: z.number().int().positive(),
      })
      .strict(),
  ),
);
route(
  "/api/learning/settings",
  "get",
  "Inspect owner learning settings and allowance",
);
route(
  "/api/learning/settings",
  "patch",
  "Enable or pause learning",
  z.toJSONSchema(
    z
      .object({ enabled: z.boolean(), generation: z.number().int().positive() })
      .strict(),
  ),
);
route(
  "/api/learning/memories",
  "get",
  "List memories for an explicit customer, job or business scope",
);
route(
  "/api/learning/memories/{id}",
  "patch",
  "Review or correct a versioned memory",
  z.toJSONSchema(reviewInput),
);
route(
  "/api/learning/memories/{id}/sources",
  "get",
  "Explain a memory using its retained source evidence",
);
route(
  "/api/conversations",
  "get",
  "List own scoped history, including historical job conversations under their original customer",
);
route(
  "/api/conversations/{id}",
  "get",
  "Read your own conversation, including read-only historical context",
);
route(
  "/api/conversations/{id}",
  "patch",
  "Exclude a conversation from further learning",
  z.toJSONSchema(
    z
      .object({
        version: z.number().int().positive(),
        excludeLearning: z.literal(true),
      })
      .strict(),
  ),
);
route(
  "/api/conversations/{id}",
  "delete",
  "Delete history, retaining memories by default",
  z.toJSONSchema(
    z
      .object({
        version: z.number().int().positive(),
        removeMemories: z.boolean().default(false),
      })
      .strict(),
  ),
);
route(
  "/api/drafts",
  "post",
  "Prepare scoped editable wording without applying it",
  z.toJSONSchema(draftInput),
);
required(required(paths["/api/drafts"]).post).parameters = [
  {
    name: "Idempotency-Key",
    in: "header",
    required: true,
    schema: { type: "string" },
  },
];
for (const path of ["/api/learning/memories", "/api/conversations"]) {
  required(required(paths[path]).get).parameters = [
    ...["customerId", "jobId"].map((name) => ({
      name,
      in: "query",
      required: false,
      schema: { type: "string" },
    })),
    {
      name: "contextVersion",
      in: "query",
      required: false,
      schema: { type: "integer", minimum: 1 },
    },
    ...(path === "/api/conversations"
      ? [
          {
            name: "offset",
            in: "query",
            required: false,
            schema: { type: "integer", minimum: 0 },
          },
        ]
      : []),
  ];
}
route(
  "/api/documents",
  "get",
  "List private documents; job filter requires customerId and contextVersion; cursor pagination",
);
route(
  "/api/documents",
  "post",
  "Create an idempotent document draft",
  z.toJSONSchema(documentWrite),
);
route(
  "/api/documents/{id}",
  "get",
  "Read a document with its fixed snapshot and fingerprints",
);
route(
  "/api/documents/{id}",
  "patch",
  "Edit the exact draft version",
  z.toJSONSchema(documentEdit),
);
route(
  "/api/documents/{id}/approve",
  "post",
  "Owner approval of exact version and content hash creates an immutable PDF",
  z.toJSONSchema(approvalInput),
);
route(
  "/api/documents/{id}/credit",
  "post",
  "Prepare a full credit note for an approved invoice",
  z.toJSONSchema(creditInput),
);
route(
  "/api/documents/{id}/pdf",
  "get",
  "Download a draft preview or the stored approved PDF with SHA-256 header",
);
route(
  "/api/documents/{id}/history",
  "get",
  "Read immutable draft versions and authors",
);
route(
  "/api/learning/forget",
  "post",
  "Owner forgets all saved business memories; retries preserve later memories",
  z.toJSONSchema(forgetMemoriesInput),
);
route("/api/document-profile", "get", "Read business document and VAT details");
route(
  "/api/document-profile",
  "put",
  "Owner updates versioned business document details",
  z.toJSONSchema(documentProfile),
);
route(
  "/api/document-templates",
  "get",
  "Read active template preference and customization history",
);
route(
  "/api/document-templates",
  "post",
  "Owner proposes a new template version",
  z.toJSONSchema(customizationInput),
);
route(
  "/api/document-templates/{id}",
  "get",
  "Read an immutable original or customized template",
);
route(
  "/api/document-templates/{id}/preview",
  "get",
  "Preview template with optional documentId; never issues a PDF",
);
route(
  "/api/document-templates/{id}/activate",
  "post",
  "Owner selects default style explicitly",
  z.toJSONSchema(
    z.object({ preferenceVersion: z.number().int().nonnegative() }).strict(),
  ),
);
route(
  "/api/document-assets",
  "post",
  "Upload binary image/jpeg, maximum 1 MB, using operation and purpose query; photos require exact job/customer/context/job version",
);
route("/api/document-assets/{id}", "get", "Download a private normalized JPEG");
const doc = {
  openapi: "3.1.0",
  info: {
    title: "Margaret API",
    version: "0.1.0",
    description:
      "Implemented local workflow contracts. Provider integration endpoints are intentionally not advertised as functional.",
  },
  servers: [{ url: "http://127.0.0.1:8787" }],
  security: [{ bearerAuth: [] }],
  components: {
    securitySchemes: {
      bearerAuth: { type: "http", scheme: "bearer", bearerFormat: "JWT" },
    },
  },
  paths,
};
const content = JSON.stringify(doc, null, 2) + "\n";
const target = new URL("../docs/openapi.json", import.meta.url);
if (process.argv.includes("--check")) {
  if ((await readFile(target, "utf8")) !== content) {
    throw new Error("OpenAPI is out of date; run npm run contracts");
  }
} else {
  await writeFile(target, content);
}
