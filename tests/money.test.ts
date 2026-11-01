import { expect, it } from "vitest";
import { QuoteInput, totals } from "../packages/domain/src/index";

it("rounds large supported quotes exactly before converting to numbers", () => {
  const { lines } = QuoteInput.parse({
    version: 1,
    lines: [
      {
        description: "Large quote",
        quantity: 9991,
        unitMinor: 99999019,
        taxBps: 9731,
      },
    ],
  });
  expect(totals(lines)).toEqual({
    net: 999090198829,
    tax: 972214672480,
    total: 1971304871309,
  });
});

it("rounds each line half up and preserves ordinary, zero-tax and free quotes", () => {
  expect(
    totals([
      {
        description: "Half minor unit",
        quantity: 1,
        unitMinor: 1,
        taxBps: 5000,
      },
      { description: "Another half", quantity: 1, unitMinor: 1, taxBps: 5000 },
    ]),
  ).toEqual({ net: 2, tax: 2, total: 4 });
  expect(
    totals([
      { description: "Painting", quantity: 3, unitMinor: 999, taxBps: 2300 },
    ]),
  ).toEqual({ net: 2997, tax: 689, total: 3686 });
  expect(
    totals([{ description: "Free", quantity: 1, unitMinor: 0, taxBps: 2300 }]),
  ).toEqual({ net: 0, tax: 0, total: 0 });
  expect(
    totals([{ description: "No tax", quantity: 2, unitMinor: 100, taxBps: 0 }]),
  ).toEqual({ net: 200, tax: 0, total: 200 });
});

it("rejects invalid transient form values and amounts beyond safe output precision", () => {
  for (const quantity of [Number.NaN, Number.POSITIVE_INFINITY, -1, 0.5]) {
    expect(() =>
      totals([{ description: "Invalid", quantity, unitMinor: 1, taxBps: 0 }]),
    ).toThrow();
  }
  expect(() =>
    totals([
      {
        description: "Too large",
        quantity: Number.MAX_SAFE_INTEGER,
        unitMinor: 2,
        taxBps: 0,
      },
    ]),
  ).toThrow("Amount exceeds supported precision");
});
