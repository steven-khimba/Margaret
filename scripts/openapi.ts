import { writeFile, readFile } from "node:fs/promises";
import { z } from "zod";
import { JobInput, QuoteInput, NoteInput } from "../packages/domain/src/index";
const paths: Record<string, any> = {};
function route(path: string, method: string, summary: string, body?: any) {
  paths[path] ??= {};
  paths[path][method] = {
    summary,
    security: [{ bearerAuth: [] }],
    ...(path.includes("{id}")
      ? {
          parameters: [
            {
              name: "id",
              in: "path",
              required: true,
              schema: { type: "string" },
            },
          ],
        }
      : {}),
    ...(body
      ? {
          requestBody: {
            required: true,
            content: { "application/json": { schema: body } },
          },
        }
      : {}),
    responses: {
      "200": { description: "Successful operation" },
      "400": { description: "Validation failed" },
      "401": { description: "Authentication required" },
      "403": { description: "Insufficient permission" },
      "409": { description: "Stale version or conflicting operation" },
      "503": { description: "Provider or configuration unavailable" },
    },
  };
}
route("/api/businesses", "get", "List business memberships");
route(
  "/api/businesses",
  "post",
  "Create the user’s owned business",
  z.toJSONSchema(z.object({ name: z.string(), country: z.enum(["IE", "GB"]) })),
);
route("/api/bootstrap", "get", "Load the current business workspace");
route("/api/jobs", "post", "Create an enquiry", z.toJSONSchema(JobInput));
route("/api/jobs/{id}", "get", "Read an authorised job");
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
  "Save a site note",
  z.toJSONSchema(NoteInput),
);
route(
  "/api/jobs/{id}/quotes",
  "post",
  "Propose a new quote version",
  z.toJSONSchema(QuoteInput),
);
paths["/api/jobs/{id}/quotes"].post.parameters.push({
  name: "Idempotency-Key",
  in: "header",
  required: true,
  schema: { type: "string" },
});
route(
  "/api/actions/{id}/approve",
  "post",
  "Approve an exact payload hash",
  z.toJSONSchema(z.object({ payloadHash: z.string().length(64) })),
);
route("/api/actions/{id}/reject", "post", "Reject a pending action");
route(
  "/api/memories",
  "post",
  "Confirm a memory",
  z.toJSONSchema(
    z.object({
      kind: z.enum(["fact", "preference", "procedure"]),
      body: z.string(),
      confirmed: z.literal(true),
    }),
  ),
);
route("/api/memories/{id}", "delete", "Forget a memory");
route("/api/export", "get", "Export business data");
route("/api/audit", "get", "Read the audit trail");
route(
  "/api/assistant",
  "post",
  "Discuss business context without executing actions",
  z.toJSONSchema(z.object({ message: z.string().min(1).max(4000) })),
);
paths["/api/assistant"].post.parameters = [
  {
    name: "Idempotency-Key",
    in: "header",
    required: true,
    schema: { type: "string" },
  },
];
route(
  "/api/voice/sessions",
  "post",
  "Experimental voice transport; disabled by default",
  z.toJSONSchema(z.object({ sdp: z.string() })),
);
route("/api/gmail/messages", "get", "Read recent Gmail message metadata");
route(
  "/api/gmail/messages/{id}/import",
  "post",
  "Import a selected Gmail message as an enquiry",
);
route("/api/connections/google", "delete", "Remove stored Google credentials");
route(
  "/api/connections/google/connect",
  "post",
  "Start read-only Google OAuth",
);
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
