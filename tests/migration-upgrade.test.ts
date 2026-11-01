import { it, expect } from "vitest";
import { PGlite } from "@electric-sql/pglite";
import { readFile } from "node:fs/promises";
import { migrationNames } from "../packages/db/src/migrations";
it("upgrades an existing quote database without treating a draft as publication", async () => {
  const pg = new PGlite();
  try {
    for (const name of migrationNames.slice(
      0,
      migrationNames.indexOf("0006_quote_publication.sql"),
    )) {
      await pg.exec(
        await readFile(
          new URL("../packages/db/migrations/" + name, import.meta.url),
          "utf8",
        ),
      );
    }
    await pg.exec(`INSERT INTO businesses(id,name,country,currency) VALUES('upgrade','Upgrade business','IE','EUR');
    INSERT INTO jobs(id,business_id,customer,title,trade,status) VALUES('job','upgrade','Customer','Painting','painting','quoted'),('expired-job','upgrade','Customer','Painting','painting','quoted');
    INSERT INTO quotes(id,business_id,job_id,version,lines,terms,net,tax,total,currency,status,token_hash,expires_at) VALUES
     ('published','upgrade','job',1,'[]','Terms',25000,0,25000,'EUR','approved','old-live',now()+interval '30 days'),
     ('draft','upgrade','job',2,'[]','Terms',30000,0,30000,'EUR','draft',NULL,NULL),
     ('old','upgrade','expired-job',1,'[]','Terms',25000,0,25000,'EUR','approved','old-expired-job',now()+interval '30 days'),
     ('expired','upgrade','expired-job',2,'[]','Terms',30000,0,30000,'EUR','approved','expired-live',now()-interval '1 day');
    INSERT INTO quote_access_tokens VALUES('old-live','upgrade','published'),('old-expired-job','upgrade','old'),('expired-live','upgrade','expired');`);
    expect(
      (await pg.query("SELECT * FROM public_quote('old-live')")).rows,
    ).toHaveLength(0);
    await pg.exec(
      await readFile(
        new URL(
          "../packages/db/migrations/0006_quote_publication.sql",
          import.meta.url,
        ),
        "utf8",
      ),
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

it("gives existing mailbox connections distinct stable generations on upgrade", async () => {
  const pg = new PGlite();
  try {
    const upgradeIndex = migrationNames.indexOf(
      "0007_connection_generation.sql",
    );
    for (const name of migrationNames.slice(0, upgradeIndex)) {
      await pg.exec(
        await readFile(
          new URL("../packages/db/migrations/" + name, import.meta.url),
          "utf8",
        ),
      );
    }
    await pg.exec(
      "INSERT INTO businesses(id,name,country,currency) VALUES('first','First business','IE','EUR'),('second','Second business','GB','GBP'); INSERT INTO connections(business_id,provider,encrypted_tokens) VALUES('first','google','existing-encrypted-first'),('second','google','existing-encrypted-second');",
    );
    const migration = await readFile(
      new URL(
        "../packages/db/migrations/0007_connection_generation.sql",
        import.meta.url,
      ),
      "utf8",
    );
    await pg.exec(migration);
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
    await pg.exec(migration);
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
