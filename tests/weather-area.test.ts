import { readFileSync } from "node:fs";
import { expect, it } from "vitest";
import { z } from "zod";
import { forecastArea, weatherRequest } from "../packages/domain/src/weather";
const grid = { areaGrid: "10km-v1" } as const;
const vectors = z
  .array(
    z.object({
      latitude: z.number(),
      longitude: z.number(),
      expectedLatitude: z.number(),
      expectedLongitude: z.number(),
    }),
  )
  .parse(
    JSON.parse(
      readFileSync(
        new URL(
          "../apps/ios/Tests/Fixtures/weather-areas.json",
          import.meta.url,
        ),
        "utf8",
      ),
    ),
  );
const distance = (
  a: { latitude: number; longitude: number },
  b: { latitude: number; longitude: number },
) => {
  const rad = Math.PI / 180;
  const dlat = (b.latitude - a.latitude) * rad;
  const dlon = (b.longitude - a.longitude) * rad;
  const h =
    Math.sin(dlat / 2) ** 2 +
    Math.cos(a.latitude * rad) *
      Math.cos(b.latitude * rad) *
      Math.sin(dlon / 2) ** 2;
  return 12742 * Math.asin(Math.min(1, Math.sqrt(h)));
};
it("matches the native grid fixtures, including hemispheres, poles and the date line", () => {
  for (const item of vectors) {
    const point = forecastArea({ ...item, ...grid });
    expect(point).toEqual({
      latitude: item.expectedLatitude,
      longitude: item.expectedLongitude,
    });
    expect(forecastArea({ ...point, ...grid })).toEqual(point);
    expect(distance(item, point)).toBeLessThan(7.2);
  }
});
it("keeps cells approximately 10 km wide at different latitudes", () => {
  for (const latitude of [-75, -53.37, 0, 53.37, 75]) {
    const center = forecastArea({ latitude, longitude: 10, ...grid });
    const east = forecastArea({
      ...center,
      longitude:
        center.longitude +
        10 / (111.195 * Math.cos((center.latitude * Math.PI) / 180)),
      ...grid,
    });
    const north = forecastArea({
      ...center,
      latitude: center.latitude + 0.09,
      ...grid,
    });
    // Column centres move between latitude bands; measure band height separately.
    for (const next of [east, { ...center, latitude: north.latitude }]) {
      expect(distance(center, next)).toBeGreaterThan(9.9);
      expect(distance(center, next)).toBeLessThan(10.1);
    }
  }
});
it("keeps legacy clients on their original grid and rejects unsupported grid versions", () => {
  expect(forecastArea({ latitude: 53.341, longitude: -6.255 })).toEqual({
    latitude: 53.35,
    longitude: -6.25,
  });
  const input = {
    latitude: 53.341,
    longitude: -6.255,
    dateTime: "2026-11-02T11:30:00Z",
    timeZone: "Europe/Dublin",
  };
  expect(weatherRequest.safeParse({ ...input, ...grid }).success).toBe(true);
  expect(weatherRequest.safeParse({ ...input, areaGrid: "20km" }).success).toBe(
    false,
  );
});
