import { readFile, writeFile, mkdir } from "node:fs/promises";
import { z } from "zod";
import { extractPreferences } from "../apps/api/src/learning-provider";
import { automaticPreference } from "../packages/domain/src/learning";
import { scorePreferences, evaluationMetrics } from "./learning-evaluation";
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
  expectedCount += scorePreferences(example.expected, []).expectedCount;
  try {
    const candidates = (
      await extractPreferences(process.env, example.text, example.scope)
    ).filter(
      (c) => automaticPreference(c) && example.text.includes(c.evidence),
    );
    const {
      matches,
      predictions: count,
      expectedCount: expected,
    } = scorePreferences(example.expected, candidates);
    predictions += count;
    expectedMatches += matches;
    if (matches !== count || matches !== expected) {
      failedIds.push(example.id);
    }
    if (example.critical && count !== matches) {
      criticalFailures++;
    }
  } catch {
    failures++;
    failedIds.push(example.id);
  }
}
// Recall prevents an extractor that always returns nothing from passing.
const { precision, recall, passed } = evaluationMetrics({
  expectedMatches,
  predictions,
  expectedCount,
  criticalFailures,
  providerFailures: failures,
});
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
