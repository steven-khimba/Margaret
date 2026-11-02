import { createHash } from "node:crypto";
import { describe, expect, it } from "vitest";
import legend from "./fixtures/metno-weather-symbols.json";
import {
  metWeatherSymbols,
  weatherSymbol,
} from "../packages/domain/src/weather-symbols";
import { weatherScene, weatherSegments } from "../apps/api/src/weather-scenes";
import { renderWeatherPixels } from "../apps/api/src/weather-artwork";
import {
  paintPrecipitation,
  precipitationStrength,
} from "../apps/api/src/weather-precipitation";
import type { WeatherArtworkRequest } from "../packages/domain/src/weather-artwork";

const period = (symbol: string) => ({
  symbol,
  periodStart: "2026-11-02T10:00:00Z",
  periodEnd: "2026-11-02T18:00:00Z",
});
function request(
  symbol: string,
  appearance: "light" | "dark",
): WeatherArtworkRequest {
  return {
    width: 160,
    height: 96,
    appearance,
    startsAt: period(symbol).periodStart,
    endsAt: period(symbol).periodEnd,
    periods: [period(symbol)],
  };
}
describe("MET Norway's published symbol vocabulary", () => {
  it("matches all 83 codes and descriptions from the pinned provider legend", () => {
    expect(legend.conditions).toBe(41);
    expect(legend.symbols).toHaveLength(83);
    expect(metWeatherSymbols.map((entry) => entry.code).sort()).toEqual(
      legend.symbols.map((entry) => entry.symbol).sort(),
    );
    for (const entry of legend.symbols) {
      expect(weatherSymbol(entry.symbol)?.label).toBe(entry.description);
    }
  });
  it("accepts the provider's legacy spellings without inventing suffixes or guessing unknown conditions", () => {
    expect(weatherSymbol("lightssleetshowersandthunder_night")).toMatchObject({
      precipitation: "sleet",
      intensity: "light",
      showers: true,
      thunder: true,
      light: "night",
    });
    expect(
      weatherSymbol("lightssnowshowersandthunder_polartwilight"),
    ).toMatchObject({
      precipitation: "snow",
      light: "twilight",
      thunder: true,
    });
    for (const code of [
      "rain_night",
      "fog_day",
      "snow_polartwilight",
      "lightrain",
      "newrain",
    ]) {
      if (code === "lightrain") {
        expect(weatherSymbol(code)?.light).toBe("constant");
      } else {
        expect(weatherSymbol(code)).toBeNull();
      }
    }
    expect(weatherScene(period("newrain"))).toMatchObject({
      sky: "unknown",
      wet: false,
    });
    expect(
      weatherScene({ ...period("newrain"), precipitationChance: 0.1 }),
    ).toMatchObject({
      sky: "unknown",
      wet: true,
      intensity: "unspecified",
    });
  });
  for (const appearance of ["light", "dark"] as const) {
    it(`renders distinct ${appearance} artwork for every published symbol`, () => {
      const hashes = new Set(
        legend.symbols.map(({ symbol }) =>
          createHash("sha256")
            .update(renderWeatherPixels(request(symbol, appearance)))
            .digest("hex"),
        ),
      );
      expect(hashes.size).toBe(83);
    });
  }
  it("does not merge intervals whose intensity, shower pattern, phase or thunder differs", () => {
    const codes = [
      "lightrain",
      "rain",
      "heavyrain",
      "rainshowers_day",
      "rainshowers_night",
      "rainshowers_polartwilight",
      "rainshowersandthunder_polartwilight",
      "sleetandthunder",
    ];
    const input = request("rain", "dark");
    input.periods = codes.map((symbol, index) => ({
      symbol,
      periodStart: new Date(
        Date.parse(input.startsAt) + index * 3600000,
      ).toISOString(),
      periodEnd: new Date(
        Date.parse(input.startsAt) + (index + 1) * 3600000,
      ).toISOString(),
    }));
    expect(weatherSegments(input)).toHaveLength(codes.length);
  });
  it("keeps precipitation type and thunder independent and does not derive intensity from interval millimetres", () => {
    for (const precipitation of ["rain", "sleet", "snow"]) {
      expect(weatherScene(period(precipitation + "andthunder"))).toMatchObject({
        precipitation,
        intensity: "moderate",
        thunder: true,
      });
      expect(
        weatherScene({
          ...period("light" + precipitation),
          precipitationMm: 50,
        }),
      ).toMatchObject({
        precipitation,
        intensity: "light",
      });
    }
  });
  it("increases actual particle coverage with each precipitation intensity", () => {
    for (const precipitation of ["rain", "snow", "sleet"]) {
      const coverage = ["light", "", "heavy"].map((prefix) => {
        const input = request(prefix + precipitation, "dark");
        const scene = weatherScene(period(prefix + precipitation));
        const strength = precipitationStrength(scene);
        const pixels = new Uint8Array(input.width * input.height * 4);
        const mask = (enabled: boolean) =>
          new Float32Array(input.width * input.height).fill(
            enabled ? strength : 0,
          );
        paintPrecipitation(
          pixels,
          input,
          {
            rain: mask(precipitation !== "snow"),
            snow: mask(precipitation !== "rain"),
            thunder: mask(false),
          },
          [{ from: 0, to: 1, scene }],
        );
        return pixels.filter((value, index) => index % 4 === 0 && value > 0)
          .length;
      });
      expect(coverage[1]).toBeGreaterThan(coverage[0] ?? Infinity);
      expect(coverage[2]).toBeGreaterThan(coverage[1] ?? Infinity);
    }
  });
});
