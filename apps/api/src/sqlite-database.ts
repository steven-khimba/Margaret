import { z } from "zod";
import type { Database } from "../../../packages/db/src/index";
import { acceptQuote, publicQuote } from "./sqlite-quotes";

export type SqlValue = string | number | null;
export interface WorkspaceStorage {
  execute(sql: string, values: SqlValue[]): Record<string, unknown>[];
  transaction<T>(run: () => Promise<T>): Promise<T>;
  owner?: (user: string) => Promise<boolean>;
}
const jsonFields = new Set(["lines", "payload", "result", "detail"]);
const timestamp = "strftime('%Y-%m-%dT%H:%M:%fZ','now')";

// SQL comes only from the application's parameterized queries, never a client.
// Keep translation bounded to the shared query dialect; unsupported syntax fails.
export function sqliteStatement(sql: string, params: unknown[] = []) {
  const values: SqlValue[] = [];
  const statement = sql
    .replace(
      /date_trunc\('month',now\(\)\)/g,
      "strftime('%Y-%m-%dT%H:%M:%fZ','now','start of month')",
    )
    .replace(
      /now\(\)\+interval '(\d+) (minutes|hours|days)'/g,
      "strftime('%Y-%m-%dT%H:%M:%fZ','now','+$1 $2')",
    )
    .replace(/now\(\)/g, timestamp)
    .replace(/::integer/g, "")
    .replace(/ FOR UPDATE(?: OF \w+)?/g, "")
    .replace(/\$(\d+)/g, (_match: string, index: string) => {
      values.push(
        z
          .union([z.string(), z.number().finite(), z.null()])
          .parse(params[Number(index) - 1]),
      );
      return "?";
    });
  return { statement, values };
}

export function workspaceDatabase(
  storage: WorkspaceStorage,
  businessId: string,
): Database {
  const make = (inTransaction: boolean): Database => {
    const db: Database = {
      async query(sql: string, params: unknown[] = []) {
        if (
          storage.owner &&
          sql ===
            "SELECT 1 FROM memberships WHERE business_id=$1 AND user_id=$2 AND role='owner'"
        ) {
          return {
            rows:
              params[0] === businessId &&
              (await storage.owner(z.string().parse(params[1])))
                ? [{ owner: true }]
                : [],
          };
        }
        if (sql === "SELECT set_config('app.business_id',$1,true)") {
          if (!inTransaction || params[0] !== businessId) {
            throw new Error("Workspace scope mismatch");
          }
          return { rows: [] };
        }
        if (sql === "SELECT * FROM public_quote($1)") {
          return publicQuote(db, z.string().parse(params[0]));
        }
        if (sql === "SELECT * FROM accept_public_quote($1,$2)") {
          return acceptQuote(
            db,
            z.string().parse(params[0]),
            z.string().parse(params[1]),
          );
        }
        const { statement, values } = sqliteStatement(sql, params);
        const rows = storage.execute(statement, values).map((row) => {
          const parsed: Record<string, unknown> = { ...row };
          for (const key of Object.keys(parsed)) {
            if (jsonFields.has(key) && typeof parsed[key] === "string") {
              parsed[key] = z.json().parse(JSON.parse(parsed[key]));
            }
          }
          return parsed;
        });
        return { rows };
      },
      transaction: (run) =>
        inTransaction ? run(db) : storage.transaction(() => run(make(true))),
    };
    return db;
  };
  return make(false);
}
