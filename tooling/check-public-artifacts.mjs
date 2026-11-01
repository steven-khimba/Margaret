import { readdir, readFile } from "node:fs/promises";
import { join } from "node:path";
const problems = [];
async function walk(dir) {
  for (const entry of await readdir(dir, { withFileTypes: true })) {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) await walk(path);
    else {
      if (/(^\.env|\.dev\.vars|\.sql$|\.map$)/.test(entry.name))
        problems.push(`${path}: private or source artifact in public output`);
      if (/\.(html|js|css|json)$/.test(entry.name)) {
        const text = await readFile(path, "utf8");
        for (const forbidden of [
          "local-owner",
          "OPENAI_API_KEY",
          "GOOGLE_CLIENT_SECRET",
          "MIGRATION_DATABASE_URL",
        ])
          if (text.includes(forbidden))
            problems.push(`${path}: server-only identifier ${forbidden}`);
        if (
          dir.startsWith("apps/site/") &&
          /https?:\/\/(127\.0\.0\.1|localhost)([:/]|\b)/.test(text)
        )
          problems.push(`${path}: localhost destination in published site`);
      }
    }
  }
}
await walk("apps/site/dist");
await walk("apps/web/dist");
if (problems.length) {
  console.error(problems.join("\n"));
  process.exitCode = 1;
} else
  console.log(
    "Public artifacts contain no development owner, server secret identifiers, source maps, SQL, env files, or local-only site destinations.",
  );
