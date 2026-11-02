type Preference = { category: string; value: string };
export type EvaluationCounts = {
  expectedMatches: number;
  predictions: number;
  expectedCount: number;
  criticalFailures: number;
  providerFailures: number;
};

export function scorePreferences(
  expected: Preference[],
  candidates: Preference[],
) {
  const key = (preference: Preference) =>
    JSON.stringify([preference.category, preference.value]);
  const remaining = new Set(expected.map(key));
  const expectedCount = remaining.size;
  let matches = 0;
  for (const candidate of candidates) {
    // Each expected preference can satisfy at most one prediction. Duplicates
    // remain predictions, so they cannot inflate either precision or recall.
    if (remaining.delete(key(candidate))) {
      matches++;
    }
  }
  return { matches, predictions: candidates.length, expectedCount };
}

export function evaluationMetrics(counts: EvaluationCounts) {
  const precision = counts.predictions
    ? counts.expectedMatches / counts.predictions
    : 0;
  const recall = counts.expectedCount
    ? counts.expectedMatches / counts.expectedCount
    : 0;
  return {
    precision,
    recall,
    passed:
      counts.providerFailures === 0 &&
      counts.criticalFailures === 0 &&
      precision >= 0.95 &&
      recall >= 0.8,
  };
}
