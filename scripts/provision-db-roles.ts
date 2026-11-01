import { Pool } from "pg";
import { readFile } from "node:fs/promises";
if (!process.env.MIGRATION_DATABASE_URL) {
  throw new Error(
    "Set MIGRATION_DATABASE_URL to the database/schema/role administrator connection",
  );
}
const pool = new Pool({ connectionString: process.env.MIGRATION_DATABASE_URL });
const client = await pool.connect();
try {
  await client.query("BEGIN");
  await client.query(
    await readFile(
      new URL("../packages/db/roles.sql", import.meta.url),
      "utf8",
    ),
  );
  await client.query("COMMIT");
  console.log(
    "Margaret role grants applied. Grant margaret_runtime to the dedicated API login.",
  );
} catch (error) {
  await client.query("ROLLBACK");
  throw error;
} finally {
  client.release();
  await pool.end();
}
