/** Use after parsing or checking a boundary; throws rather than hiding missing data. */
export function required<T>(
  value: T | null | undefined,
  message = "Required value is missing",
): T {
  if (value === null || value === undefined) {
    throw new Error(message);
  }
  return value;
}
