import { readFile } from "node:fs/promises";
import { DatabaseSync } from "node:sqlite";
import { PGlite } from "@electric-sql/pglite";
import { expect, it } from "vitest";
import { cloudflareSchema } from "../packages/db/src/cloudflare-schema";
import {
  learningContextMigration,
  learningMigration,
} from "../packages/db/src/workspace-migrations";
import { migrationNames } from "../packages/db/src/migrations";

const seed =
  "INSERT INTO businesses(id,name,country,currency) VALUES('upgrade','Upgrade','IE','EUR'); INSERT INTO jobs(id,business_id,customer,title,trade) VALUES('job','upgrade','Original customer','Painting','painting'); INSERT INTO notes(id,business_id,job_id,author_id,body) VALUES('note','upgrade','job','owner','Preserved note'); INSERT INTO memories(id,business_id,kind,body,source,confirmed_by) VALUES('legacy','upgrade','fact','Unscoped customer detail','owner_instruction','owner');";
const movedJob =
  "INSERT INTO jobs(id,business_id,customer,title,trade) VALUES('moved','upgrade','Previous customer','Moved job','painting'); INSERT INTO notes(id,business_id,job_id,author_id,body) VALUES('moved-note','upgrade','moved','owner','Original customer detail'); UPDATE jobs SET customer_id='job',context_version=2,version=2 WHERE id='moved';";
const fixture = (name: string) =>
  readFile(new URL("./fixtures/" + name, import.meta.url), "utf8");

it.each(["original", "hardened"])(
  "upgrades populated %s SQLite v2 without losing notes or customer isolation",
  async (variant) => {
    const db = new DatabaseSync(":memory:");
    try {
      db.exec(cloudflareSchema("upgrade"));
      db.exec(seed);
      db.exec(
        variant === "original"
          ? await fixture("learning-v2-sqlite.sql")
          : learningMigration("upgrade"),
      );
      db.exec(movedJob);
      const hasContext = db
        .prepare("PRAGMA table_info(notes)")
        .all()
        .some((column) => column.name === "customer_id");
      db.exec(learningContextMigration(hasContext));
      expect(
        db.prepare("SELECT version FROM schema_version").get()?.version,
      ).toBe(3);
      expect(
        db
          .prepare(
            "SELECT body,customer_id,context_version FROM notes WHERE id='note'",
          )
          .get(),
      ).toMatchObject({
        body: "Preserved note",
        customer_id: "job",
        context_version: 1,
      });
      expect(
        db.prepare("SELECT status FROM memories WHERE id='legacy'").get()
          ?.status,
      ).toBe("review");
      expect(() =>
        db.exec(
          "INSERT INTO notes(id,business_id,job_id,author_id,body,customer_id,context_version) VALUES('bad','upgrade','job','owner','Bad','other',1)",
        ),
      ).toThrow("Note context mismatch");
      expect(
        db.prepare("SELECT body FROM notes WHERE id='moved-note'").get()?.body,
      ).toBe("Original customer detail");
      expect(
        db
          .prepare(
            "SELECT id FROM notes WHERE job_id='moved' AND customer_id=(SELECT customer_id FROM jobs WHERE id='moved') AND context_version=(SELECT context_version FROM jobs WHERE id='moved')",
          )
          .all(),
      ).toEqual([]);
      // A repeated forward step must neither fail nor quarantine new confirmed facts.
      db.exec(
        "UPDATE memories SET status='confirmed',source='owner_instruction' WHERE id='legacy'",
      );
      db.exec(learningContextMigration(true));
      expect(db.prepare("SELECT status FROM memories").get()?.status).toBe(
        "confirmed",
      );
    } finally {
      db.close();
    }
  },
);

it.each(["original", "hardened"])(
  "forward upgrades populated %s PostgreSQL learning databases",
  async (variant) => {
    const pg = new PGlite();
    try {
      for (const name of migrationNames.slice(
        0,
        migrationNames.indexOf("0008_learning.sql"),
      )) {
        await pg.exec(
          await readFile(
            new URL("../packages/db/migrations/" + name, import.meta.url),
            "utf8",
          ),
        );
      }
      await pg.exec(seed);
      await pg.exec(
        variant === "original"
          ? await fixture("learning-v2-postgres.sql")
          : await readFile(
              new URL(
                "../packages/db/migrations/0008_learning.sql",
                import.meta.url,
              ),
              "utf8",
            ),
      );
      await pg.exec(movedJob);
      const forward = await readFile(
        new URL(
          "../packages/db/migrations/0009_note_context.sql",
          import.meta.url,
        ),
        "utf8",
      );
      await pg.exec(forward);
      expect(
        (
          await pg.query(
            "SELECT body,customer_id,context_version FROM notes WHERE id='note'",
          )
        ).rows[0],
      ).toMatchObject({
        body: "Preserved note",
        customer_id: "job",
        context_version: 1,
      });
      expect(
        (await pg.query<Record<string, unknown>>("SELECT status FROM memories"))
          .rows[0]?.status,
      ).toBe("review");
      await expect(
        pg.exec(
          "INSERT INTO notes(id,business_id,job_id,author_id,body,customer_id,context_version) VALUES('bad','upgrade','job','owner','Bad','other',1)",
        ),
      ).rejects.toThrow("Note context mismatch");
      await pg.exec(
        "UPDATE memories SET status='confirmed',source='owner_instruction' WHERE id='legacy'",
      );
      await pg.exec(forward);
      expect(
        (await pg.query<Record<string, unknown>>("SELECT status FROM memories"))
          .rows[0]?.status,
      ).toBe("confirmed");
    } finally {
      await pg.close();
    }
  },
);
