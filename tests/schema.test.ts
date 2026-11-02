import { it, expect } from "vitest";
import { PGlite } from "@electric-sql/pglite";
import { readFile } from "node:fs/promises";
import { DatabaseSync } from "node:sqlite";
import { cloudflareSchema } from "../packages/db/src/cloudflare-schema";
import { z } from "zod";

it.each(["SQLite", "PostgreSQL"])(
  "binds notes to the original customer context in a fresh %s database",
  async (engine) => {
    const sqlite =
      engine === "SQLite" ? new DatabaseSync(":memory:") : undefined;
    const pg = engine === "PostgreSQL" ? new PGlite() : undefined;
    const exec = async (sql: string) => {
      if (sqlite) {
        sqlite.exec(sql);
      }
      if (pg) {
        await pg.exec(sql);
      }
    };
    const rows = async (sql: string) =>
      sqlite ? sqlite.prepare(sql).all() : (await pg?.query(sql))?.rows;
    try {
      await exec(
        sqlite
          ? "PRAGMA foreign_keys=ON;" + cloudflareSchema("fresh")
          : await readFile(
              new URL("../packages/db/schema/postgres.sql", import.meta.url),
              "utf8",
            ),
      );
      await exec(`
        INSERT INTO businesses(id,name,country,currency) VALUES('fresh','Fresh business','IE','EUR');
        INSERT INTO jobs(id,business_id,customer,title,trade) VALUES('job','fresh','Original customer','Painting','painting');
        INSERT INTO notes(id,business_id,job_id,author_id,body) VALUES('note','fresh','job','owner','Original customer detail');
      `);
      expect(
        z
          .array(
            z.object({ customer_id: z.string(), context_version: z.number() }),
          )
          .parse(await rows("SELECT customer_id,context_version FROM notes")),
      ).toEqual([{ customer_id: "job", context_version: 1 }]);
      await expect(
        exec(
          "INSERT INTO notes(id,business_id,job_id,author_id,body,customer_id,context_version) VALUES('bad','fresh','job','owner','Wrong context','missing',1)",
        ),
      ).rejects.toThrow("Note context mismatch");
      await exec(`
        INSERT INTO customers(id,business_id,name) VALUES('replacement','fresh','Replacement');
        UPDATE jobs SET customer_id='replacement',context_version=2 WHERE id='job';
      `);
      expect(
        await rows(
          "SELECT n.id FROM notes n JOIN jobs j ON j.id=n.job_id AND j.business_id=n.business_id WHERE n.customer_id=j.customer_id AND n.context_version=j.context_version",
        ),
      ).toEqual([]);
      expect(
        z
          .array(z.object({ body: z.string() }))
          .parse(await rows("SELECT body FROM notes WHERE id='note'")),
      ).toEqual([{ body: "Original customer detail" }]);
    } finally {
      sqlite?.close();
      await pg?.close();
    }
  },
);
it("requires explicit publication and rejects expired quotes in a fresh database", async () => {
  const pg = new PGlite();
  try {
    await pg.exec(
      await readFile(
        new URL("../packages/db/schema/postgres.sql", import.meta.url),
        "utf8",
      ),
    );
    await pg.exec(`INSERT INTO businesses(id,name,country,currency) VALUES('fresh','Fresh business','IE','EUR');
    INSERT INTO jobs(id,business_id,customer,title,trade,status) VALUES('job','fresh','Customer','Painting','painting','quoted'),('expired-job','fresh','Customer','Painting','painting','quoted');
    INSERT INTO quotes(id,business_id,job_id,version,lines,terms,net,tax,total,currency,status,token_hash,expires_at) VALUES
     ('published','fresh','job',1,'[]','Terms',25000,0,25000,'EUR','approved','old-live',now()+interval '30 days'),
     ('draft','fresh','job',2,'[]','Terms',30000,0,30000,'EUR','draft',NULL,NULL),
     ('old','fresh','expired-job',1,'[]','Terms',25000,0,25000,'EUR','approved','old-expired-job',now()+interval '30 days'),
     ('expired','fresh','expired-job',2,'[]','Terms',30000,0,30000,'EUR','approved','expired-live',now()-interval '1 day');
    INSERT INTO quote_access_tokens VALUES('old-live','fresh','published'),('old-expired-job','fresh','old'),('expired-live','fresh','expired');`);
    expect(
      (await pg.query("SELECT * FROM public_quote('old-live')")).rows,
    ).toHaveLength(0);
    await pg.exec(
      "UPDATE jobs SET published_quote_id='published' WHERE id='job'; UPDATE jobs SET published_quote_id='expired' WHERE id='expired-job';",
    );
    expect(
      (
        await pg.query<{ published_quote_id: string | null }>(
          "SELECT published_quote_id FROM jobs WHERE id='job'",
        )
      ).rows[0]?.published_quote_id,
    ).toBe("published");
    expect(
      (await pg.query("SELECT * FROM public_quote('old-live')")).rows,
    ).toHaveLength(1);
    expect(
      (
        await pg.query<{ accepted: boolean }>(
          "SELECT * FROM accept_public_quote('old-live','Customer')",
        )
      ).rows[0]?.accepted,
    ).toBe(true);
    expect(
      (await pg.query("SELECT * FROM public_quote('old-expired-job')")).rows,
    ).toHaveLength(0);
    expect(
      (
        await pg.query<{ accepted: boolean }>(
          "SELECT * FROM accept_public_quote('expired-live','Customer')",
        )
      ).rows[0]?.accepted,
    ).toBe(false);
  } finally {
    await pg.close();
  }
});

it("gives new mailbox connections distinct generations and preserves them on token refresh", async () => {
  const pg = new PGlite();
  try {
    await pg.exec(
      await readFile(
        new URL("../packages/db/schema/postgres.sql", import.meta.url),
        "utf8",
      ),
    );
    await pg.exec(
      "INSERT INTO businesses(id,name,country,currency) VALUES('first','First business','IE','EUR'),('second','Second business','GB','GBP'); INSERT INTO connections(business_id,provider,encrypted_tokens) VALUES('first','google','existing-encrypted-first'),('second','google','existing-encrypted-second');",
    );
    const before = (
      await pg.query<{ generation: string; encrypted_tokens: string }>(
        "SELECT generation,encrypted_tokens FROM connections ORDER BY business_id",
      )
    ).rows;
    expect(before).toHaveLength(2);
    expect(new Set(before.map((row) => row.generation)).size).toBe(2);
    expect(before.map((row) => row.encrypted_tokens)).toEqual([
      "existing-encrypted-first",
      "existing-encrypted-second",
    ]);
    for (const row of before) {
      expect(row.generation).toMatch(/^[a-f0-9-]{36}$/);
    }
    await pg.exec("UPDATE connections SET updated_at=now()");
    expect(
      (
        await pg.query(
          "SELECT generation,encrypted_tokens FROM connections ORDER BY business_id",
        )
      ).rows,
    ).toEqual(before);
  } finally {
    await pg.close();
  }
});
