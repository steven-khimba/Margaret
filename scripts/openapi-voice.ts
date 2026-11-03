import {
  callAttachmentSave,
  callAttachmentAnalysisInput,
} from "../packages/domain/src/call-attachments";
import { voiceScheduleSubmission } from "../packages/domain/src/schedule";
import { z } from "zod";
import type { createOpenAPIPaths } from "./openapi-builder";
import { JobInput } from "../packages/domain/src/index";
import { boundLearningContext } from "../packages/domain/src/learning";
import { voiceNoteSubmission } from "../packages/domain/src/notes";
import { jobSearchInput } from "../packages/domain/src/job-search";

export function addVoicePaths({
  route,
}: ReturnType<typeof createOpenAPIPaths>) {
  route(
    "/api/voice/schedule",
    "post",
    "Save an explicitly reviewed planned time with exact job context and idempotent retry",
    z.toJSONSchema(voiceScheduleSubmission),
  );
  route(
    "/api/voice/attachments",
    "post",
    "Save explicitly reviewed call attachments as an idempotent job note",
    z.toJSONSchema(callAttachmentSave),
  );
  route(
    "/api/voice/attachments/analyze",
    "post",
    "Read saved attachments for the current call using a bounded, deduplicated provider request",
    z.toJSONSchema(callAttachmentAnalysisInput),
  );
  route(
    "/api/documents/{id}/attachments/{fileId}",
    "get",
    "Download an immutable supporting file bound to this document snapshot",
  );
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
  route(
    "/api/voice",
    "get",
    "Check native voice availability for this business",
  );
  route(
    "/api/voice/jobs/search",
    "post",
    "Read-only office search across business jobs and current notes, including archived history",
    z.toJSONSchema(jobSearchInput),
  );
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
          jobSearch: z.boolean().default(false),
          jobContinuity: z.boolean().default(false),
          spokenReview: z.boolean().default(false),
          draftRevision: z.boolean().default(false),
          callReliability: z.boolean().default(false),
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
}
