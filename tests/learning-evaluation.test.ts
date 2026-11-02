import { readFile } from "node:fs/promises";
import { expect, it } from "vitest";
import { z } from "zod";
import {
  evaluationMetrics,
  scorePreferences,
} from "../scripts/learning-evaluation";

const warm = { category: "tone", value: "warm" };
const brief = { category: "detail", value: "brief" };

it("matches each expected preference once and penalises duplicate predictions", () => {
  expect(scorePreferences([warm, brief], [warm, warm, warm])).toEqual({
    matches: 1,
    predictions: 3,
    expectedCount: 2,
  });
  expect(scorePreferences([warm, warm], [warm])).toEqual({
    matches: 1,
    predictions: 1,
    expectedCount: 1,
  });
  expect(scorePreferences([warm, brief], [brief, warm])).toEqual({
    matches: 2,
    predictions: 2,
    expectedCount: 2,
  });
});

it("rejects the duplicate-heavy extractor that previously passed with five of 42 preferences", async () => {
  const suite = z
    .object({
      cases: z.array(
        z.object({
          expected: z.array(
            z.object({ category: z.string(), value: z.string() }),
          ),
          critical: z.boolean(),
        }),
      ),
    })
    .parse(
      JSON.parse(
        await readFile(
          new URL("./fixtures/learning-evaluation.json", import.meta.url),
          "utf8",
        ),
      ),
    );
  const counts = {
    expectedMatches: 0,
    predictions: 0,
    expectedCount: 0,
    criticalFailures: 0,
    providerFailures: 0,
  };
  let unique = 0;
  for (const example of suite.cases) {
    const first = example.expected[0];
    const candidates =
      first && unique < 5 ? Array.from({ length: 8 }, () => first) : [];
    if (candidates.length) {
      unique++;
    }
    const score = scorePreferences(example.expected, candidates);
    counts.expectedMatches += score.matches;
    counts.predictions += score.predictions;
    counts.expectedCount += score.expectedCount;
    if (example.critical && score.predictions !== score.matches) {
      counts.criticalFailures++;
    }
  }
  const result = evaluationMetrics(counts);
  expect(counts.expectedCount).toBe(42);
  expect(counts.expectedMatches).toBe(5);
  expect(result.precision).toBe(5 / 40);
  expect(result.recall).toBe(5 / 42);
  expect(result.passed).toBe(false);
});

it("keeps the quality thresholds and fails closed on critical or provider failures", () => {
  const counts = {
    expectedMatches: 19,
    predictions: 20,
    expectedCount: 23,
    criticalFailures: 0,
    providerFailures: 0,
  };
  expect(evaluationMetrics(counts).passed).toBe(true);
  expect(evaluationMetrics({ ...counts, expectedCount: 24 }).passed).toBe(
    false,
  );
  expect(evaluationMetrics({ ...counts, predictions: 21 }).passed).toBe(false);
  expect(evaluationMetrics({ ...counts, criticalFailures: 1 }).passed).toBe(
    false,
  );
  expect(evaluationMetrics({ ...counts, providerFailures: 1 }).passed).toBe(
    false,
  );
  expect(
    evaluationMetrics({ ...counts, expectedMatches: 0, predictions: 0 }).passed,
  ).toBe(false);
});
