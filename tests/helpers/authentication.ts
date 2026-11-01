import { DatabaseSync } from "node:sqlite";
import { readFile } from "node:fs/promises";
import { createAuth } from "../../apps/api/src/auth";
import { authService } from "../../apps/api/src/auth-native";
export async function authentication(
  origin = "http://127.0.0.1:5190",
  env: Record<string, string> = {},
) {
  const database = new DatabaseSync(":memory:");
  database.exec(
    await readFile(
      new URL(
        "../../packages/db/auth-migrations/0001_auth.sql",
        import.meta.url,
      ),
      "utf8",
    ),
  );
  const codes = new Map<string, string>();
  const auth = createAuth({
    database,
    origin,
    secret: "only-for-isolated-tests-never-production-123456",
    env,
    sendCode: async (email, code) => {
      codes.set(email, code);
    },
  });
  const service = authService(
    auth,
    {
      async query(sql, values) {
        return database.prepare(sql).all(...values);
      },
    },
    origin,
  );
  return { auth, service, database, codes, close: () => database.close() };
}
