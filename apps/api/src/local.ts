import { processLearning } from "./learning-engine";
import { DatabaseSync } from "node:sqlite";
import { getMigrations } from "better-auth/db/migration";
import { createAuth } from "./auth";
import { authService, nativeSchema } from "./auth-native";
import { migrationNames } from "../../../packages/db/src/migrations";
import { serve } from "@hono/node-server";
import { PGlite, type Transaction } from "@electric-sql/pglite";
import { readFile, mkdir, writeFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { createApp } from "./server";
import type { Database } from "../../../packages/db/src/index";
const data =
  process.env.MARGARET_DATA_DIR ||
  fileURLToPath(new URL("../../../.data/", import.meta.url));
await mkdir(data, { recursive: true });
try {
  process.loadEnvFile(fileURLToPath(new URL("../../../.env", import.meta.url)));
} catch (e: unknown) {
  if (!(e instanceof Error) || !("code" in e) || e.code !== "ENOENT") {
    throw e;
  }
}
if (!process.env.TOKEN_KEY) {
  const keyPath = data + "/token-key";
  try {
    process.env.TOKEN_KEY = await readFile(keyPath, "utf8");
  } catch (e: unknown) {
    if (!(e instanceof Error) || !("code" in e) || e.code !== "ENOENT") {
      throw e;
    }
    process.env.TOKEN_KEY = btoa(
      String.fromCharCode(...crypto.getRandomValues(new Uint8Array(32))),
    );
    await writeFile(keyPath, process.env.TOKEN_KEY, { mode: 0o600 });
  }
}
const pg = new PGlite(data);
await pg.transaction(async (tx) => {
  await tx.exec(
    "CREATE TABLE IF NOT EXISTS schema_migrations(name text PRIMARY KEY,applied_at timestamptz DEFAULT now())",
  );
  for (const name of migrationNames) {
    if (
      (await tx.query("SELECT 1 FROM schema_migrations WHERE name=$1", [name]))
        .rows.length
    ) {
      continue;
    }
    await tx.exec(
      await readFile(
        new URL("../../../packages/db/migrations/" + name, import.meta.url),
        "utf8",
      ),
    );
    await tx.query("INSERT INTO schema_migrations(name) VALUES($1)", [name]);
  }
});
const adapt = (p: PGlite | Transaction): Database => ({
  query: (sql, params) => p.query<Record<string, unknown>>(sql, params),
  transaction: (fn) =>
    "transaction" in p
      ? p.transaction((tx: Transaction) => fn(adapt(tx)))
      : fn(adapt(p)),
});
const db = adapt(pg);
await db.query(
  "INSERT INTO businesses(id,name,country,currency,plan) VALUES ('local-business','Your business','IE','EUR','team') ON CONFLICT DO NOTHING",
);
await db.query(
  "INSERT INTO memberships VALUES ('local-business','local-owner','owner') ON CONFLICT DO NOTHING",
);
const authenticationDB = new DatabaseSync(data + "/auth.sqlite");
const origin = process.env.WEB_ORIGIN || "http://127.0.0.1:5188";
const auth = createAuth({
  database: authenticationDB,
  origin,
  secret: process.env.AUTH_SECRET || process.env.TOKEN_KEY || "",
  env: process.env,
  async sendCode() {
    throw new Error(
      "Use the Cloudflare Email binding or the isolated auth test server for email sign-in",
    );
  },
});
await (await getMigrations(auth.options)).runMigrations();
authenticationDB.exec(nativeSchema);
const authentication = authService(
  auth,
  {
    async query(sql, values) {
      return authenticationDB.prepare(sql).all(...values);
    },
  },
  origin,
);
const app = createApp({
  db,
  authenticate: authentication.authenticate,
  authHandler: authentication.handler,
  local: true,
  env: process.env,
  publicUrl: "http://127.0.0.1:" + (process.env.LOCAL_API_PORT || "8787"),
});
serve(
  {
    fetch: app.fetch,
    port: Number(process.env.LOCAL_API_PORT || 8787),
    hostname: "127.0.0.1",
  },
  (info) =>
    console.log(
      `Margaret local API http://127.0.0.1:${info.port} — sign-in required`,
    ),
);

// The local composition root drives the same durable jobs as production.
let processingLearning = false;
setInterval(() => {
  if (processingLearning) {
    return;
  }
  processingLearning = true;
  processLearning(db, "local-business", process.env)
    .catch(() => console.error("learning_worker_failed"))
    .finally(() => {
      processingLearning = false;
    });
}, 5000).unref();
