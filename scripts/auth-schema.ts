import { DatabaseSync } from "node:sqlite";
import { writeFile } from "node:fs/promises";
import { getMigrations } from "better-auth/db/migration";
import { createAuth } from "../apps/api/src/auth";
import { nativeSchema } from "../apps/api/src/auth-native";
const database = new DatabaseSync(":memory:");
const auth = createAuth({
  database,
  origin: "http://localhost:8787",
  secret: "schema-generation-only-not-a-live-secret",
  env: {},
  sendCode: async () => {},
});
const migration = await getMigrations(auth.options);
await writeFile(
  new URL("../packages/db/auth-migrations/0001_auth.sql", import.meta.url),
  (await migration.compileMigrations()) + "\n" + nativeSchema + ";\n",
);
database.close();
