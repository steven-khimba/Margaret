import { migrationNames } from "../packages/db/src/migrations";
import { Pool } from "pg";
import { readFile } from "node:fs/promises";
if (!process.env.MIGRATION_DATABASE_URL) {
  throw new Error(
    "Set MIGRATION_DATABASE_URL to the database migration-owner connection",
  );
}
const pool = new Pool({ connectionString: process.env.MIGRATION_DATABASE_URL });
const c = await pool.connect();
try {
  await c.query("BEGIN");
  await c.query("SELECT pg_advisory_xact_lock(730418)");
  await c.query(
    "CREATE TABLE IF NOT EXISTS schema_migrations(name text PRIMARY KEY,applied_at timestamptz DEFAULT now())",
  );
  for (const name of migrationNames) {
    if (
      (await c.query("SELECT 1 FROM schema_migrations WHERE name=$1", [name]))
        .rowCount
    ) {
      continue;
    }
    await c.query(
      await readFile(
        new URL("../packages/db/migrations/" + name, import.meta.url),
        "utf8",
      ),
    );
    await c.query("INSERT INTO schema_migrations(name) VALUES($1)", [name]);
  }
  await c.query("COMMIT");
  console.log("Migrations applied");
} catch (e) {
  await c.query("ROLLBACK");
  throw e;
} finally {
  c.release();
  await pool.end();
}
