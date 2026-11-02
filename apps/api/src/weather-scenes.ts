import type {
  WeatherArtworkPeriod,
  WeatherArtworkRequest,
} from "../../../packages/domain/src/weather-artwork";
import {
  weatherSymbol,
  type WeatherCloud,
  type WeatherIntensity,
  type WeatherLight,
  type WeatherPrecipitation,
} from "../../../packages/domain/src/weather-symbols";

export type WeatherScene = {
  key: string;
  sky: WeatherCloud | "unknown";
  precipitation: WeatherPrecipitation;
  intensity: WeatherIntensity | "unspecified";
  light: WeatherLight;
  showers: boolean;
  thunder: boolean;
  wet: boolean;
};
export type WeatherSegment = { from: number; to: number; scene: WeatherScene };
const unknown: WeatherScene = {
  key: "unknown",
  sky: "unknown",
  precipitation: "none",
  intensity: "none",
  light: "constant",
  showers: false,
  thunder: false,
  wet: false,
};
export function weatherScene(period: WeatherArtworkPeriod): WeatherScene {
  const condition = weatherSymbol(period.symbol);
  const possible =
    period.hasPrecipitationChance === true ||
    (period.precipitationChance ?? 0) > 0 ||
    (period.precipitationMm ?? 0) > 0;
  const fallback =
    possible && (!condition || condition.precipitation === "none");
  const sky = condition?.cloud ?? "unknown";
  const result: WeatherScene = {
    key: "",
    sky: fallback && ["clear", "fair"].includes(sky) ? "partlyCloudy" : sky,
    precipitation: fallback ? "rain" : (condition?.precipitation ?? "none"),
    intensity: fallback ? "unspecified" : (condition?.intensity ?? "none"),
    light: condition?.light ?? "constant",
    showers: condition?.showers ?? false,
    thunder: condition?.thunder ?? false,
    wet: possible || (condition !== null && condition.precipitation !== "none"),
  };
  result.key = [
    result.sky,
    result.precipitation,
    result.intensity,
    result.light,
    result.showers,
    result.thunder,
  ].join(":");
  return result;
}
export function weatherSegments(
  input: WeatherArtworkRequest,
): WeatherSegment[] {
  const start = Date.parse(input.startsAt);
  const duration = Date.parse(input.endsAt) - start;
  const segments: WeatherSegment[] = [];
  let cursor = 0;
  for (const period of input.periods) {
    const from = Math.max(
      0,
      (Date.parse(period.periodStart) - start) / duration,
    );
    const to = Math.min(1, (Date.parse(period.periodEnd) - start) / duration);
    if (to <= from) {
      continue;
    }
    if (from > cursor) {
      segments.push({ from: cursor, to: from, scene: unknown });
    }
    const next = weatherScene(period);
    const last = segments.at(-1);
    if (last?.to === from && last.scene.key === next.key) {
      last.to = to;
    } else {
      segments.push({ from, to, scene: next });
    }
    cursor = to;
  }
  if (cursor < 1) {
    segments.push({ from: cursor, to: 1, scene: unknown });
  }
  return segments;
}
export function smooth(value: number) {
  const unit = Math.max(0, Math.min(1, value));
  return unit * unit * (3 - 2 * unit);
}
export function weatherWeight(segment: WeatherSegment, position: number) {
  const edge = Math.min(0.09, (segment.to - segment.from) * 0.45);
  return (
    smooth((position - segment.from + edge) / (2 * edge)) *
    smooth((segment.to + edge - position) / (2 * edge))
  );
}
