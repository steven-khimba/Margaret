import { documentStyleContext } from "./document-records";
import { boundLearningContext } from "../../../packages/domain/src/learning";
import { resolveScope, selectedContext } from "./learning-context";
import { reserveVoiceLearning } from "./voice-learning";
import { z } from "zod";
import { JobInput } from "../../../packages/domain/src/index";
import { confirmedVoiceJob } from "./job-creation";
import type { Services } from "./context";
import { fail } from "./context";
import { jobSearchInput } from "../../../packages/domain/src/job-search";
import { searchJobs, voiceJobOverview } from "./job-search";
import { boundedVoiceContext } from "./voice-context";

export function registerVoice(services: Services) {
  const { app, config, office, scoped } = services;
  app.post("/api/voice/jobs/search", async (c) => {
    const principal = c.get("principal");
    office(principal);
    const input = jobSearchInput.parse(await c.req.json());
    return c.json(
      await scoped(principal, (tx) => searchJobs(tx, principal, input)),
    );
  });
  app.post("/api/voice/jobs", async (c) => {
    const p = c.get("principal");
    office(p);
    const input = z
      .object({
        operation: z.uuid(),
        confirmed: z.literal(true),
        job: JobInput.strict(),
      })
      .strict()
      .parse(await c.req.json());
    return c.json(
      await confirmedVoiceJob(services, p, input.operation, input.job),
      201,
    );
  });
  app.get("/api/voice", (c) => {
    const principal = c.get("principal");
    return c.json({
      available: principal.role !== "crew" && !!config.voice?.available,
    });
  });
  app.post("/api/voice/sessions", async (c) => {
    const principal = c.get("principal");
    office(principal);
    const input = z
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
        sdp: z.string().startsWith("v=0").max(100_000),
      })
      .strict()
      .parse(await c.req.json());
    if (!config.voice?.available) {
      fail(503, "Calling Margaret is not set up yet.");
    }
    const context = await scoped(principal, async (tx) => {
      const scope = await resolveScope(tx, principal, input.context);
      await reserveVoiceLearning(
        tx,
        principal,
        scope,
        input.operation,
        input.excludeLearning,
        config.env.RETAIN_VOICE_TRANSCRIPTS === "true",
      );
      const selected = {
        ...(await selectedContext(tx, principal, scope, "")),
        jobOverview: await voiceJobOverview(tx, principal, Date.now()),
      };
      if (input.commercialDocuments) {
        return boundedVoiceContext({
          ...selected,
          documentTemplate: await documentStyleContext(tx, principal),
        });
      }
      return boundedVoiceContext(selected);
    });
    return c.json(
      await config.voice.create(
        principal.userId,
        input.operation,
        input.sdp,
        context,
        input.addressLookup,
        input.weatherLookup,
        input.spokenEircode,
        input.codeCapture,
        input.commercialDocuments,
        input.endCall,
        input.automaticDocumentDrafts,
        input.noteManagement,
        input.jobSearch,
        input.jobContinuity,
        input.spokenReview && input.jobContinuity,
        input.draftRevision &&
          input.spokenReview &&
          input.jobContinuity &&
          input.automaticDocumentDrafts &&
          input.commercialDocuments,
        input.callReliability && input.jobContinuity,
      ),
      201,
    );
  });
  app.post("/api/voice/sessions/:operation/end", async (c) => {
    const principal = c.get("principal");
    office(principal);
    const operation = z.uuid().parse(c.req.param("operation"));
    if (!config.voice) {
      fail(503, "Calling Margaret is not set up yet.");
    }
    return c.json(await config.voice.stop(principal.userId, operation));
  });
}
