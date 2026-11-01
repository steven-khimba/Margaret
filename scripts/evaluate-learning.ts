import { readFile, writeFile, mkdir } from "node:fs/promises";
import { z } from "zod";
import { extractPreferences } from "../apps/api/src/learning-provider";
import { automaticPreference } from "../packages/domain/src/learning";
const fixtureSchema = z.object({
  version: z.number(),
  cases: z.array(
    z.object({
      id: z.string(),
      scope: z.string(),
      text: z.string(),
      expected: z.array(z.object({ category: z.string(), value: z.string() })),
      critical: z.boolean(),
    }),
  ),
});
if (!process.argv.includes("--live") || !process.env.OPENAI_API_KEY) {
  throw new Error(
    "Provider evaluation requires --live and a server-only OPENAI_API_KEY. No provider request was made.",
  );
}
const suite = fixtureSchema.parse(
  JSON.parse(
    await readFile(
      new URL("../tests/fixtures/learning-evaluation.json", import.meta.url),
      "utf8",
    ),
  ),
);
let expectedMatches = 0,
  predictions = 0,
  expectedCount = 0,
  criticalFailures = 0,
  failures = 0;
const failedIds: string[] = [];
for (const example of suite.cases) {
  expectedCount += example.expected.length;
  try {
    const candidates = (
      await extractPreferences(process.env, example.text, example.scope)
    ).filter(
      (c) => automaticPreference(c) && example.text.includes(c.evidence),
    );
    predictions += candidates.length;
    const matches = candidates.filter((c) =>
      example.expected.some(
        (e) => e.category === c.category && e.value === c.value,
      ),
    ).length;
    expectedMatches += matches;
    if (matches !== candidates.length || matches !== example.expected.length) {
      failedIds.push(example.id);
    }
    if (example.critical && candidates.length !== matches) {
      criticalFailures++;
    }
  } catch {
    failures++;
    failedIds.push(example.id);
  }
}
const precision = predictions ? expectedMatches / predictions : 0;
const recall = expectedCount ? expectedMatches / expectedCount : 0;
// Recall prevents an extractor that always returns nothing from passing.
const passed =
  failures === 0 &&
  criticalFailures === 0 &&
  precision >= 0.95 &&
  recall >= 0.8;
const report = {
  suiteVersion: suite.version,
  model: process.env.REASONING_MODEL || "gpt-6.1-sol",
  cases: suite.cases.length,
  precision,
  recall,
  criticalFailures,
  providerFailures: failures,
  failedIds,
  passed,
  evaluatedAt: new Date().toISOString(),
};
await mkdir("artifacts/learning", { recursive: true });
await writeFile(
  "artifacts/learning/provider-evaluation.json",
  JSON.stringify(report, null, 2) + "\n",
);
console.log(JSON.stringify(report));
if (!passed) {
  process.exitCode = 1;
}
