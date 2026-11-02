import type { WeatherForecasts } from "./weather-forecasts";
import { jobRecord } from "../../../packages/domain/src/contracts";
import { required } from "../../../packages/domain/src/required";
import type { Hono } from "hono";
import { fail } from "./http-error";
import { type Principal } from "../../../packages/domain/src/index";
import type { Database } from "../../../packages/db/src/index";
import type { VoiceCalls } from "./voice-calls";
export type Config = {
  db: Database;
  authenticate?: (
    request: Request,
    responseHeaders?: Headers,
  ) => Promise<string | null>;
  authHandler?: (request: Request) => Promise<Response>;
  local?: boolean;
  env: Record<string, string | undefined>;
  voice?: VoiceCalls;
  weather?: WeatherForecasts;
  publicUrl: string;
  // Supplied only by the private Durable Object gateway after session and membership checks.
  principal?: Principal;
  publicTokenScope?: string;
};
export const id = () => crypto.randomUUID();
export { fail };
export const esc = (s: string) =>
  s.replace(/[&<>"']/g, (c) =>
    required(
      { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[
        c
      ],
    ),
  );
export function createServices(
  app: Hono<{ Variables: { principal: Principal } }>,
  config: Config,
) {
  const { db, env } = config;
  const scoped = <T>(p: Principal, fn: (tx: Database) => Promise<T>) =>
    db.transaction(async (tx) => {
      await tx.query("SELECT set_config('app.business_id',$1,true)", [
        p.businessId,
      ]);
      return fn(tx);
    });
  const audit = async (
    tx: Database,
    p: Principal,
    kind: string,
    entity: string,
    detail = {},
  ) =>
    tx.query(
      "INSERT INTO audit(id,business_id,actor_id,kind,entity_id,detail) VALUES($1,$2,$3,$4,$5,$6)",
      [id(), p.businessId, p.userId, kind, entity, JSON.stringify(detail)],
    );
  const job = async (
    tx: Database,
    p: Principal,
    jobId: string,
    options: { lock?: boolean } = {},
  ) => {
    const { rows } = await tx.query(
      "SELECT * FROM jobs WHERE id=$1 AND business_id=$2" +
        (p.role === "crew" ? " AND assigned_to=$3" : "") +
        (options.lock ? " FOR UPDATE" : ""),
      p.role === "crew"
        ? [jobId, p.businessId, p.userId]
        : [jobId, p.businessId],
    );
    return jobRecord.passthrough().parse(rows[0] || fail(404, "Job not found"));
  };
  const office = (p: Principal) => {
    if (p.role === "crew") {
      fail(403, "Office access required");
    }
  };
  return { app, config, db, env, scoped, audit, job, office };
}
export type Services = ReturnType<typeof createServices>;
