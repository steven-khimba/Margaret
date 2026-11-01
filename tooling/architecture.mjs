import ts from "typescript";
import { readFile, readdir } from "node:fs/promises";
import { createHash } from "node:crypto";
import { relative, join } from "node:path";
const root = process.cwd(),
  problems = [],
  debt = {};
async function walk(dir) {
  for (const entry of await readdir(dir, { withFileTypes: true })) {
    if (
      [
        "node_modules",
        "dist",
        ".astro",
        ".wrangler",
        ".data",
        "public",
        "Margaret.xcodeproj",
      ].includes(entry.name)
    )
      continue;
    const path = join(dir, entry.name);
    if (entry.isDirectory()) await walk(path);
    else if (/\.(ts|tsx|astro)$/.test(path)) await check(path);
  }
}
async function check(path) {
  const source = await readFile(path, "utf8"),
    file = relative(root, path).replaceAll("\\", "/");
  const sf = ts.createSourceFile(
    file,
    source,
    ts.ScriptTarget.Latest,
    true,
    path.endsWith(".tsx") ? ts.ScriptKind.TSX : ts.ScriptKind.TS,
  );
  if (!file.endsWith(".astro")) {
    const lines = source
      .split("\n")
      .filter((l) => l.trim() && !l.trim().startsWith("//")).length;
    const limit = file === "apps/web/src/main.tsx" ? 850 : 500;
    if (lines > limit)
      problems.push(
        `${file}: ${lines} nonblank lines exceeds ${limit}; extract a cohesive module.`,
      );
    function visit(n) {
      if (n.kind === ts.SyntaxKind.AnyKeyword) {
        const key =
          file +
          ":" +
          createHash("sha256")
            .update(n.parent.getText(sf))
            .digest("hex")
            .slice(0, 16);
        debt[key] = (debt[key] || 0) + 1;
      }
      if (
        ts.isCallExpression(n) &&
        ts.isIdentifier(n.expression) &&
        n.expression.text === "fetch" &&
        file.startsWith("apps/web/src/") &&
        file !== "apps/web/src/client.ts"
      )
        problems.push(`${file}: all browser HTTP must use client.ts.`);
      if (
        ts.isIdentifier(n) &&
        n.text === "process" &&
        file.startsWith("packages/domain/")
      )
        problems.push(`${file}: domain code cannot read process state.`);
      if (
        ts.isCallExpression(n) &&
        ts.isIdentifier(n.expression) &&
        n.expression.text === "fetch" &&
        file.startsWith("packages/")
      )
        problems.push(`${file}: shared packages cannot perform network IO.`);
      ts.forEachChild(n, visit);
    }
    visit(sf);
  }
  if (
    file.startsWith("apps/") &&
    /src\//.test(file) &&
    /eslint-disable|@ts-ignore|@ts-nocheck/.test(source)
  )
    problems.push(`${file}: inline suppression is forbidden.`);
  if (file.startsWith("apps/web/") || file.startsWith("apps/site/")) {
    if (
      /\b(?:OPENAI_API_KEY|GOOGLE_CLIENT_SECRET|TOKEN_KEY|MIGRATION_DATABASE_URL)\b/.test(
        source,
      )
    )
      problems.push(
        `${file}: server secret names must never enter browser or marketing source.`,
      );
  }
}
for (const dir of ["apps", "packages", "scripts", "tests"]) await walk(dir);
const siteConfig = ts.parseConfigFileTextToJson(
  "apps/site/wrangler.jsonc",
  await readFile("apps/site/wrangler.jsonc", "utf8"),
);
if (siteConfig.error) problems.push("Public site Wrangler config must parse.");
else {
  for (const binding of [
    "d1_databases",
    "hyperdrive",
    "kv_namespaces",
    "r2_buckets",
    "durable_objects",
    "services",
    "secrets_store_secrets",
  ])
    if (binding in siteConfig.config)
      problems.push(
        `Public site cannot bind private infrastructure: ${binding}`,
      );
  if (
    siteConfig.config.assets?.directory !== "./dist" ||
    siteConfig.config.assets?.run_worker_first !== true
  )
    problems.push("Public assets must pass through the site security Worker.");
}
const allowed = JSON.parse(await readFile("tooling/type-debt.json", "utf8"));
for (const [key, count] of Object.entries(debt))
  if (count > (allowed.annotations[key] || 0))
    problems.push(
      `New explicit any: ${key}. Use a typed contract or parse unknown input; do not expand the baseline.`,
    );
// Baseline entries may disappear as code improves; they never permit debt in another file or annotation.
if (problems.length) {
  console.error(problems.join("\n"));
  process.exitCode = 1;
} else
  console.log(
    `Architecture source checks passed (${Object.values(debt).reduce((a, b) => a + b, 0)} individually pinned legacy any annotations; zero new annotations).`,
  );
