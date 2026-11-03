import { extractPreferences } from "./learning-provider";
import { attachVoiceTranscript } from "./voice-sideband";
import { VoiceTranscript } from "./voice-learning";
import { processLearning } from "./learning-engine";
import { WorkspaceScheduler } from "./workspace-scheduler";
import { DurableObject } from "cloudflare:workers";
import type {
  DurableObjectState,
  Request as WorkerRequest,
  Response as WorkerResponse,
} from "@cloudflare/workers-types";
import { z } from "zod";
import { documentSchema } from "../../../packages/db/src/document-schema";
import { noteFileSchema } from "../../../packages/db/src/note-file-schema";
import { cloudflareSchema } from "../../../packages/db/src/cloudflare-schema";
import { workspaceDatabase } from "./sqlite-database";
import { workspaceIdentity } from "./workspace-directory";
import { createApp } from "./server";
import type { WorkerEnv } from "./worker-env";
import { VoiceCalls } from "./voice-calls";
import { WeatherForecasts } from "./weather-forecasts";
import { WorkspaceForecastStorage } from "./workspace-forecast-storage";

// There is no public route to this object. Only the Worker binding can call it.
// A business has its own SQLite database; another business's rows cannot be read.
export class BusinessWorkspace extends DurableObject<WorkerEnv> {
  private readonly voice: VoiceCalls;
  private readonly scheduler: WorkspaceScheduler;
  private readonly forecasts: WeatherForecasts;
  constructor(
    private readonly state: DurableObjectState,
    env: WorkerEnv,
  ) {
    super(state, env);
    this.scheduler = new WorkspaceScheduler(state.storage);
    this.forecasts = new WeatherForecasts(
      undefined,
      Date.now,
      new WorkspaceForecastStorage(state.storage),
    );
    this.voice = new VoiceCalls(
      {
        read: () => state.storage.get("voice:state"),
        write: (value) => state.storage.put("voice:state", value),
        schedule: (when) => this.scheduler.schedule("voice", when),
      },
      {
        key: env.OPENAI_API_KEY,
        enabled: env.ENABLE_LIVE,
        monthlyStartCap: env.VOICE_MONTHLY_START_CAP,
        reasoningModel: env.VOICE_REASONING_MODEL,
        observe: async (provider, user, operation) => {
          const row = state.storage.sql
            .exec("SELECT business_id FROM workspace_identity WHERE id=1")
            .toArray()[0];
          if (!row || !env.OPENAI_API_KEY) {
            throw new Error("Workspace unavailable");
          }
          const bid = z.string().parse(row.business_id);
          const capture = state.storage.sql
            .exec(
              "SELECT excluded FROM conversations WHERE business_id=? AND id=?",
              bid,
              operation,
            )
            .toArray()[0];
          if (!capture || capture.excluded !== 0) {
            return;
          }
          await attachVoiceTranscript(
            provider,
            env.OPENAI_API_KEY,
            new VoiceTranscript(this.database(bid), bid, user, operation),
            () => this.scheduleLearning(bid),
          );
        },
      },
    );
    state.storage.sql.exec(
      "CREATE TABLE IF NOT EXISTS workspace_identity(id integer PRIMARY KEY CHECK(id=1),business_id text NOT NULL)",
    );
  }
  override async alarm() {
    await this.scheduler.consumed("voice");
    try {
      await this.voice.expire();
    } finally {
      await this.scheduler.arm();
    }
    const row = this.state.storage.sql
      .exec("SELECT business_id FROM workspace_identity WHERE id=1")
      .toArray()[0];
    if (!row) {
      return;
    }
    const bid = z.string().parse(row.business_id);
    await this.scheduler.consumed("learning");
    const work = processLearning(
      this.database(bid),
      bid,
      this.learningEnv(),
      Date.now(),
      extractPreferences,
      (when) => this.scheduler.schedule("learning", when),
    )
      .catch(async () => {
        await this.scheduler.schedule("learning", Date.now() + 60000);
      })
      .finally(() => this.scheduleLearning(bid));
    // Learning runs outside the alarm handler so the next call deadline can fire
    // while a model request is still pending. The persisted lease handles restarts.
    this.state.waitUntil(work);
  }
  override async fetch(incoming: WorkerRequest): Promise<WorkerResponse> {
    const request = new Request(incoming.url, {
      method: incoming.method,
      headers: Array.from(incoming.headers.entries()),
      ...(["GET", "HEAD"].includes(incoming.method)
        ? {}
        : { body: await incoming.arrayBuffer() }),
    });
    // Hono uses DOM response declarations; workerd supplies the same Response
    // object with its additional cf/webSocket properties at this runtime boundary.
    return (await this.handleRequest(request)) as unknown as WorkerResponse;
  }
  private async handleRequest(request: Request): Promise<Response> {
    const path = new URL(request.url).pathname;
    const isPublic =
      /^\/q\/[^/]+$/.test(path) ||
      ["/oauth/google/callback", "/oauth/google/start"].includes(path);
    const raw = request.headers.get("X-Margaret-Workspace");
    const identity = raw ? workspaceIdentity.parse(JSON.parse(raw)) : undefined;
    const bid =
      identity?.business.id ??
      z.uuid().parse(request.headers.get("X-Margaret-Public-Workspace"));
    if (
      (!isPublic && !identity) ||
      path === "/api/businesses" ||
      (!path.startsWith("/api/") && !isPublic)
    ) {
      return Response.json(
        { error: "Workspace route unavailable" },
        { status: 404 },
      );
    }
    const ready = await this.state.blockConcurrencyWhile(async () => {
      const known = this.state.storage.sql
        .exec("SELECT business_id FROM workspace_identity WHERE id=1")
        .toArray()[0];
      if (known && known.business_id !== bid) {
        return false;
      }
      if (!known) {
        if (!identity) {
          return false;
        }
        this.state.storage.transactionSync(() => {
          this.state.storage.sql.exec(cloudflareSchema(bid));
          this.state.storage.sql.exec(
            "INSERT INTO workspace_identity VALUES(1,?)",
            bid,
          );
          const b = identity.business;
          this.state.storage.sql.exec(
            "INSERT INTO businesses(id,name,country,currency) VALUES(?,?,?,?)",
            b.id,
            b.name,
            b.country,
            b.currency,
          );
        });
      }
      // Add the self-contained document feature to an existing pilot workspace
      // without recreating customer, job or learning records.
      if (
        !this.state.storage.sql
          .exec(
            "SELECT name FROM sqlite_master WHERE type='table' AND name='document_profiles'",
          )
          .toArray().length
      ) {
        this.state.storage.transactionSync(() => {
          this.state.storage.sql.exec(documentSchema(bid));
        });
      }
      // Existing private workspaces retain all records when contact details gain a phone field.
      const columns = this.state.storage.sql
        .exec("PRAGMA table_info(customers)")
        .toArray();
      if (!columns.some((column) => column.name === "phone")) {
        this.state.storage.sql.exec(
          "ALTER TABLE customers ADD COLUMN phone text NOT NULL DEFAULT ''",
        );
      }
      const jobColumns = this.state.storage.sql
        .exec("PRAGMA table_info(jobs)")
        .toArray();
      if (!jobColumns.some((column) => column.name === "archived_at")) {
        this.state.storage.sql.exec(
          "ALTER TABLE jobs ADD COLUMN archived_at text",
        );
      }
      if (!jobColumns.some((column) => column.name === "duration_minutes")) {
        this.state.storage.sql.exec(
          "ALTER TABLE jobs ADD COLUMN duration_minutes integer CHECK(duration_minutes BETWEEN 1 AND 1440)",
        );
      }
      const noteColumns = this.state.storage.sql
        .exec("PRAGMA table_info(notes)")
        .toArray();
      if (
        !this.state.storage.sql
          .exec(
            "SELECT name FROM sqlite_master WHERE type='table' AND name='note_files'",
          )
          .toArray().length
      ) {
        this.state.storage.transactionSync(() =>
          this.state.storage.sql.exec(noteFileSchema(bid)),
        );
      }
      this.state.storage.transactionSync(() => {
        if (!noteColumns.some((column) => column.name === "version")) {
          this.state.storage.sql.exec(
            "ALTER TABLE notes ADD COLUMN version integer NOT NULL DEFAULT 1 CHECK(version>0)",
          );
        }
        if (!noteColumns.some((column) => column.name === "status")) {
          this.state.storage.sql.exec(
            "ALTER TABLE notes ADD COLUMN status text NOT NULL DEFAULT 'active' CHECK(status IN ('active','archived'))",
          );
        }
      });
      const oauthColumns = this.state.storage.sql
        .exec("PRAGMA table_info(oauth_pending)")
        .toArray();
      if (!oauthColumns.some((column) => column.name === "client")) {
        this.state.storage.transactionSync(() => {
          this.state.storage.sql.exec(
            "ALTER TABLE oauth_pending ADD COLUMN client text NOT NULL DEFAULT 'web' CHECK(client IN ('web','ios'))",
          );
          this.state.storage.sql.exec(
            "ALTER TABLE oauth_pending ADD COLUMN browser_started integer NOT NULL DEFAULT 1 CHECK(browser_started IN (0,1))",
          );
        });
      }
      return true;
    });
    if (!ready) {
      return Response.json({ error: "Workspace unavailable" }, { status: 404 });
    }
    const db = this.database(bid);
    const response = await createApp({
      db,
      authenticate: async () => identity?.principal.userId ?? null,
      ...(identity ? { principal: identity.principal } : {}),
      publicTokenScope: bid,
      voice: this.voice,
      weather: this.forecasts,
      env: {
        WEB_ORIGIN: this.env.WEB_ORIGIN,
        ...this.learningEnv(),
        OPENAI_API_KEY:
          this.env.ENABLE_ASSISTANT === "true"
            ? this.env.OPENAI_API_KEY
            : undefined,
        ENABLE_LIVE: "false",
        RETAIN_VOICE_TRANSCRIPTS: this.env.RETAIN_VOICE_TRANSCRIPTS,
        GOOGLE_CLIENT_ID: this.env.GOOGLE_CLIENT_ID,
        GOOGLE_CLIENT_SECRET: this.env.GOOGLE_CLIENT_SECRET,
        GOOGLE_TEST_MAILBOX: this.env.GOOGLE_TEST_MAILBOX,
        TOKEN_KEY: this.env.TOKEN_KEY,
      },
      publicUrl: this.env.PUBLIC_URL,
    }).fetch(request);
    await this.scheduleLearning(bid);
    return response;
  }
  private learningEnv() {
    return {
      OPENAI_API_KEY: this.env.OPENAI_API_KEY,
      REASONING_MODEL: this.env.REASONING_MODEL,
      ENABLE_LEARNING: this.env.ENABLE_LEARNING,
      LEARNING_MODE: this.env.LEARNING_MODE,
      LEARNING_TASK_CAP: this.env.LEARNING_TASK_CAP,
      AI_TASK_CAP: this.env.AI_TASK_CAP,
    };
  }
  private async scheduleLearning(bid: string) {
    if (this.env.ENABLE_LEARNING !== "true" || !this.env.OPENAI_API_KEY) {
      return;
    }
    const row = this.state.storage.sql
      .exec(
        "SELECT min(CASE WHEN state='running' THEN lease_until ELSE due_at END) AS due FROM learning_jobs WHERE business_id=? AND ((state='pending' AND attempts<3) OR state='running')",
        bid,
      )
      .toArray()[0];
    if (typeof row?.due === "string") {
      await this.scheduler.schedule("learning", Date.parse(row.due));
    }
    await this.scheduler.arm();
  }
  private database(bid: string) {
    return workspaceDatabase(
      {
        execute: (sql, values) =>
          this.state.storage.sql.exec(sql, ...values).toArray(),
        transaction: async (run) => {
          // A rejected blockConcurrencyWhile resets the object and loses typed
          // HTTP errors. Roll back within the lock, then rethrow outside it.
          const outcome = await this.state.blockConcurrencyWhile(async () => {
            try {
              return {
                ok: true as const,
                value: await this.state.storage.transaction(run),
              };
            } catch (error) {
              return { ok: false as const, error };
            }
          });
          if (!outcome.ok) {
            throw outcome.error;
          }
          return outcome.value;
        },
        owner: async (user) => {
          if (!this.env.DIRECTORY_DB) {
            throw new Error("Directory unavailable");
          }
          return !!(await this.env.DIRECTORY_DB.prepare(
            "SELECT 1 FROM memberships WHERE business_id=? AND user_id=? AND role='owner'",
          )
            .bind(bid, user)
            .first());
        },
      },
      bid,
    );
  }
}
