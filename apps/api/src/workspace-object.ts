import { DurableObject } from "cloudflare:workers";
import type {
  DurableObjectState,
  Request as WorkerRequest,
  Response as WorkerResponse,
} from "@cloudflare/workers-types";
import { z } from "zod";
import { cloudflareSchema } from "../../../packages/db/src/cloudflare-schema";
import { workspaceDatabase } from "./sqlite-database";
import { workspaceIdentity } from "./workspace-directory";
import { createApp } from "./server";
import type { WorkerEnv } from "./worker-env";

// There is no public route to this object. Only the Worker binding can call it.
// A business has its own SQLite database; another business's rows cannot be read.
export class BusinessWorkspace extends DurableObject<WorkerEnv> {
  constructor(
    private readonly state: DurableObjectState,
    env: WorkerEnv,
  ) {
    super(state, env);
    state.storage.sql.exec(
      "CREATE TABLE IF NOT EXISTS workspace_identity(id integer PRIMARY KEY CHECK(id=1),business_id text NOT NULL)",
    );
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
      /^\/q\/[^/]+$/.test(path) || path === "/oauth/google/callback";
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
      return true;
    });
    if (!ready) {
      return Response.json({ error: "Workspace unavailable" }, { status: 404 });
    }
    const db = workspaceDatabase(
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
    return createApp({
      db,
      authenticate: async () => identity?.principal.userId ?? null,
      ...(identity ? { principal: identity.principal } : {}),
      publicTokenScope: bid,
      env: {
        WEB_ORIGIN: this.env.WEB_ORIGIN,
        ENABLE_LIVE: "false",
        GOOGLE_CLIENT_ID: this.env.GOOGLE_CLIENT_ID,
        GOOGLE_CLIENT_SECRET: this.env.GOOGLE_CLIENT_SECRET,
        GOOGLE_TEST_MAILBOX: this.env.GOOGLE_TEST_MAILBOX,
        TOKEN_KEY: this.env.TOKEN_KEY,
      },
      publicUrl: this.env.PUBLIC_URL,
    }).fetch(request);
  }
}
