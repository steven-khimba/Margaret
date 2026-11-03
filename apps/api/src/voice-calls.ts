import { z } from "zod";
import { voiceWelcome } from "./voice-welcome";
import { voiceSessionConfig } from "./voice-session-config";
import { digest } from "./providers";
import { fail } from "./http-error";

const duration = 600_000;
const callSchema = z.object({
  operation: z.uuid(),
  user: z.string(),
  hash: z.string(),
  created: z.number(),
  expires: z.number(),
  stage: z.enum(["creating", "active", "ending", "ended", "unknown"]),
  provider: z.string().optional(),
  answer: z.string().optional(),
});
const stateSchema = z.object({
  month: z.string(),
  starts: z.number().int().nonnegative(),
  calls: z.array(callSchema),
});
type Call = z.infer<typeof callSchema>;
type State = z.infer<typeof stateSchema>;
export interface VoiceStorage {
  read(): Promise<unknown>;
  write(value: State): Promise<void>;
  schedule(when: number): Promise<void>;
}
export type VoiceAnswer = {
  operation: string;
  sdp: string;
  expiresAt: number;
  welcome: string;
};
export class VoiceCalls {
  private queue: Promise<void> = Promise.resolve();
  private readonly monthlyStartCap: number;
  constructor(
    private readonly storage: VoiceStorage,
    private readonly config: {
      key?: string | undefined;
      enabled?: string | undefined;
      monthlyStartCap?: string | undefined;
      reasoningModel?: string | undefined;
      now?: () => number;
      fetch?: typeof fetch;
      observe?: (
        providerId: string,
        user: string,
        operation: string,
      ) => Promise<void>;
    },
  ) {
    this.monthlyStartCap = z.coerce
      .number()
      .int()
      .min(1)
      .max(1000)
      .catch(10)
      .parse(config.monthlyStartCap);
  }
  get available() {
    return this.config.enabled === "true" && !!this.config.key;
  }
  private now() {
    return this.config.now?.() ?? Date.now();
  }
  private async locked<T>(run: (state: State) => T | Promise<T>): Promise<T> {
    const previous = this.queue;
    let release = () => {};
    this.queue = new Promise<void>((resolve) => {
      release = resolve;
    });
    await previous;
    try {
      const raw = await this.storage.read();
      const month = new Date(this.now()).toISOString().slice(0, 7);
      const state = raw
        ? stateSchema.parse(raw)
        : { month, starts: 0, calls: [] };
      if (state.month !== month) {
        state.month = month;
        state.starts = 0;
      }
      const result = await run(state);
      await this.storage.write(state);
      return result;
    } finally {
      release();
    }
  }
  private answer(call: Call): VoiceAnswer {
    if (call.stage !== "active" || !call.answer) {
      fail(
        409,
        "This call already started or ended. Check the call before trying again.",
      );
    }
    return {
      operation: call.operation,
      sdp: call.answer,
      expiresAt: call.expires,
      welcome: voiceWelcome(call.created),
    };
  }
  async create(
    user: string,
    operation: string,
    sdp: string,
    context: string,
    addressLookup = false,
    weatherLookup = false,
    spokenEircode = false,
    codeCapture = false,
    commercialDocuments = false,
    endCall = false,
    automaticDocumentDrafts = false,
    noteManagement = false,
    jobSearch = false,
    jobContinuity = false,
    spokenReview = false,
    draftRevision = false,
    callReliability = false,
  ) {
    if (!this.available) {
      fail(503, "Calling Margaret is not set up yet.");
    }
    await this.expire(false);
    const hash = await digest(
      jobContinuity
        ? JSON.stringify({
            sdp,
            addressLookup,
            weatherLookup,
            spokenEircode,
            codeCapture,
            commercialDocuments,
            endCall,
            automaticDocumentDrafts,
            noteManagement,
            jobSearch,
            jobContinuity,
            ...(spokenReview ? { spokenReview } : {}),
            ...(draftRevision ? { draftRevision } : {}),
            ...(callReliability ? { callReliability } : {}),
          })
        : jobSearch
          ? JSON.stringify({
              sdp,
              addressLookup,
              weatherLookup,
              spokenEircode,
              codeCapture,
              commercialDocuments,
              endCall,
              automaticDocumentDrafts,
              noteManagement,
              jobSearch,
            })
          : noteManagement
            ? JSON.stringify({
                sdp,
                addressLookup,
                weatherLookup,
                spokenEircode,
                codeCapture,
                commercialDocuments,
                endCall,
                automaticDocumentDrafts,
                noteManagement,
              })
            : endCall || automaticDocumentDrafts
              ? JSON.stringify({
                  sdp,
                  addressLookup,
                  weatherLookup,
                  spokenEircode,
                  codeCapture,
                  commercialDocuments,
                  endCall,
                  automaticDocumentDrafts,
                })
              : commercialDocuments
                ? JSON.stringify({
                    sdp,
                    addressLookup,
                    weatherLookup,
                    spokenEircode,
                    codeCapture,
                    commercialDocuments,
                  })
                : codeCapture
                  ? JSON.stringify({
                      sdp,
                      addressLookup,
                      weatherLookup,
                      spokenEircode,
                      codeCapture,
                    })
                  : spokenEircode
                    ? JSON.stringify({
                        sdp,
                        addressLookup,
                        weatherLookup,
                        spokenEircode,
                      })
                    : weatherLookup
                      ? JSON.stringify({ sdp, addressLookup, weatherLookup })
                      : addressLookup
                        ? JSON.stringify({ sdp, addressLookup })
                        : sdp,
    );
    const reservation = await this.locked(async (state) => {
      const existing = state.calls.find((call) => call.operation === operation);
      if (existing) {
        if (existing.user !== user || existing.hash !== hash) {
          fail(409, "Call reference already used.");
        }
        return { cached: this.answer(existing), created: existing.created };
      }
      if (state.calls.some((call) => call.stage !== "ended")) {
        fail(409, "A call is already open. End it before calling again.");
      }
      if (state.starts >= this.monthlyStartCap) {
        fail(403, "The pilot calling allowance has been reached.");
      }
      const created = this.now();
      state.calls = state.calls.filter(
        (call) => call.created > created - 86_400_000,
      );
      state.calls.push({
        operation,
        user,
        hash,
        created,
        expires: created + duration,
        stage: "creating",
      });
      state.starts += 1;
      // Persist the reservation before the provider mutation. Ambiguous starts are never retried.
      await this.storage.schedule(created + duration);
      return { cached: undefined, created };
    });
    if (reservation.cached) {
      return reservation.cached;
    }
    let result: { session: { id: string }; transport: { sdp: string } };
    let rejected = false;
    let knownProvider: string | undefined;
    const deadline = new AbortController();
    const timeout = setTimeout(() => deadline.abort(), 25_000);
    try {
      const response = await (this.config.fetch ?? fetch)(
        "https://api.openai.com/v1/live/sessions",
        {
          method: "POST",
          signal: deadline.signal,
          headers: {
            Authorization: `Bearer ${this.config.key}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({
            session: {
              ...voiceSessionConfig(
                context,
                this.config.reasoningModel,
                addressLookup,
                weatherLookup,
                spokenEircode,
                codeCapture,
                voiceWelcome(reservation.created),
                commercialDocuments,
                endCall,
                automaticDocumentDrafts,
                noteManagement,
                jobSearch,
                jobContinuity,
                spokenReview,
                draftRevision,
                callReliability,
              ),
              client: {
                data_channel: {
                  allowed_client_events: [
                    "session.close",
                    "session.commentary.append",
                    "response.item.create",
                    "response.create",
                    ...(codeCapture ? ["session.instructions.append"] : []),
                  ],
                  allowed_server_events: [
                    { type: "session.started" },
                    { type: "session.closed" },
                    ...(callReliability
                      ? [{ type: "session.output_transcript.delta" }]
                      : []),
                    { type: "error" },
                    ...(codeCapture
                      ? [
                          { type: "session.input_transcript.delta" },
                          { type: "session.instructions.appended" },
                        ]
                      : []),
                    {
                      type: "response.event",
                      response_event: "response.output_item.done",
                    },
                  ],
                },
              },
            },
            transport: { type: "webrtc", sdp },
          }),
        },
      );
      if (!response.ok) {
        rejected = true;
        throw new Error("Voice session unavailable");
      }
      const payload: unknown = await response.json();
      const identity = z
        .object({ session: z.object({ id: z.string().min(1).max(256) }) })
        .safeParse(payload);
      if (identity.success) {
        knownProvider = identity.data.session.id;
      }
      result = z
        .object({
          session: z.object({ id: z.string().min(1).max(256) }),
          transport: z.object({
            type: z.literal("webrtc"),
            sdp: z.string().min(10).max(100_000),
          }),
        })
        .parse(payload);
    } catch {
      await this.locked(async (state) => {
        const call = state.calls.find((item) => item.operation === operation);
        if (call && call.stage !== "ended") {
          call.stage = rejected ? "ended" : "unknown";
          if (knownProvider) {
            call.provider = knownProvider;
          }
        }
      });
      if (knownProvider) {
        await this.stop(user, operation);
      }
      fail(
        503,
        "The call could not be connected. No automatic retry was made.",
      );
    } finally {
      // Completed requests must not keep their old object alive until the deadline.
      clearTimeout(timeout);
    }
    // Attach before the SDP answer reaches the client. Failure leaves the saved
    // transcript incomplete, so this call cannot activate learned preferences.
    try {
      await this.config.observe?.(result.session.id, user, operation);
    } catch {
      /* Calling remains available without learning. */
    }
    const cancelled = await this.locked(async (state) => {
      const call = state.calls.find((item) => item.operation === operation);
      if (!call) {
        throw new Error("Missing voice reservation");
      }
      call.provider = result.session.id;
      const stopped = call.stage !== "creating" || this.now() >= call.expires;
      call.stage = stopped ? "ending" : "active";
      if (!stopped) {
        call.answer = result.transport.sdp;
      }
      return stopped;
    });
    if (cancelled) {
      await this.stop(user, operation);
      fail(409, "This call was cancelled.");
    }
    return this.locked(async (state) =>
      this.answer(
        callSchema.parse(
          state.calls.find((item) => item.operation === operation),
        ),
      ),
    );
  }
  async stop(user: string, operation: string) {
    const call = await this.locked(async (state) => {
      let current = state.calls.find((item) => item.operation === operation);
      if (!current) {
        state.calls = state.calls.filter(
          (item) =>
            item.created > this.now() - 86_400_000 || item.stage !== "ended",
        );
        if (state.calls.length >= 100) {
          fail(403, "Too many call references. Try again later.");
        }
        current = {
          operation,
          user,
          hash: "cancelled",
          created: this.now(),
          expires: this.now(),
          stage: "ended",
        };
        state.calls.push(current);
      }
      if (current.user !== user) {
        fail(403, "This call belongs to another person.");
      }
      if (current.stage === "ended") {
        return undefined;
      }
      current.stage = "ending";
      delete current.answer;
      return { ...current };
    });
    if (!call) {
      return { ended: true };
    }
    if (!call.provider) {
      // Creation is still pending, or its outcome is unknown. Its result/alarm will reconcile it.
      return { ended: false };
    }
    const deadline = new AbortController();
    const timeout = setTimeout(() => deadline.abort(), 15_000);
    let response: Response | undefined;
    try {
      response = await (this.config.fetch ?? fetch)(
        `https://api.openai.com/v1/live/sessions/${encodeURIComponent(call.provider)}/hangup`,
        {
          method: "POST",
          signal: deadline.signal,
          headers: { Authorization: `Bearer ${this.config.key}` },
        },
      ).catch(() => undefined);
    } finally {
      clearTimeout(timeout);
    }
    if (!response || (!response.ok && response.status !== 404)) {
      await this.storage.schedule(this.now() + 30_000);
      fail(
        503,
        "The microphone is off, but the server disconnect could not be confirmed.",
      );
    }
    await this.locked(async (state) => {
      const current = state.calls.find((item) => item.operation === operation);
      if (current) {
        current.stage = "ended";
        delete current.answer;
      }
    });
    return { ended: true };
  }
  async expire(retryEnding = true) {
    const expired = await this.locked(async (state) =>
      state.calls
        .filter(
          (call) =>
            call.stage !== "ended" &&
            (call.expires <= this.now() ||
              (retryEnding && call.stage === "ending" && !!call.provider)),
        )
        .map((call) => ({ ...call })),
    );
    for (const call of expired) {
      if (call.provider) {
        await this.stop(call.user, call.operation);
      } else {
        await this.locked(async (state) => {
          const current = state.calls.find(
            (item) => item.operation === call.operation,
          );
          if (current) {
            current.stage = "ended";
          }
        });
      }
    }
    const next = await this.locked(async (state) =>
      state.calls
        .filter((call) => call.stage !== "ended")
        .map((call) => call.expires),
    );
    if (next.length) {
      await this.storage.schedule(
        Math.max(this.now() + 100, Math.min(...next)),
      );
    }
  }
}
