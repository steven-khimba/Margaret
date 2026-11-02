import { Pool } from "pg";
import { readFile } from "node:fs/promises";
if (!process.env.DATABASE_ADMIN_URL) {
  throw new Error(
    "Set DATABASE_ADMIN_URL to the empty database schema-owner connection",
  );
}
const pool = new Pool({ connectionString: process.env.DATABASE_ADMIN_URL });
const c = await pool.connect();
try {
  await c.query("BEGIN");
  await c.query("SELECT pg_advisory_xact_lock(730418)");
  await c.query(
    await readFile(
      new URL("../packages/db/schema/postgres.sql", import.meta.url),
      "utf8",
    ),
  );
  await c.query("COMMIT");
  console.log("Database initialized");
} catch (e) {
  await c.query("ROLLBACK");
  throw e;
} finally {
  c.release();
  await pool.end();
}
