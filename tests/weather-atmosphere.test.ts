import { describe, expect, it } from "vitest";
import legend from "./fixtures/metno-weather-symbols.json";
import {
  renderWeatherPixels,
  weatherArtwork,
} from "../apps/api/src/weather-artwork";
import {
  weatherArtworkResponse,
  type WeatherArtworkRequest,
} from "../packages/domain/src/weather-artwork";

function request(
  symbol: string,
  appearance: "light" | "dark",
): WeatherArtworkRequest {
  return {
    width: 160,
    height: 96,
    appearance,
    startsAt: "2026-11-02T10:00:00Z",
    endsAt: "2026-11-02T18:00:00Z",
    periods: [
      {
        periodStart: "2026-11-02T10:00:00Z",
        periodEnd: "2026-11-02T18:00:00Z",
        symbol,
      },
    ],
  };
}
function luminance(channels: number[]) {
  return channels.reduce((sum, value, channel) => {
    const unit = value / 255;
    const linear =
      unit <= 0.04045 ? unit / 12.92 : ((unit + 0.055) / 1.055) ** 2.4;
    return sum + linear * ([0.2126, 0.7152, 0.0722][channel] ?? 0);
  }, 0);
}
describe("Atmospheric weather backgrounds", () => {
  for (const appearance of ["light", "dark"] as const) {
    it(`keeps even 68% secondary ink readable over every ${appearance} sky pixel`, () => {
      let minimum = Infinity;
      for (const symbol of [
        ...legend.symbols.map((entry) => entry.symbol),
        "unknown",
      ]) {
        const pixels = renderWeatherPixels(request(symbol, appearance));
        for (let offset = 0; offset < pixels.length; offset += 4) {
          const background = Array.from(pixels.subarray(offset, offset + 3));
          const ink = appearance === "dark" ? 255 : 0;
          const foreground = background.map(
            (value) => ink * 0.68 + value * 0.32,
          );
          const back = luminance(background),
            front = luminance(foreground);
          minimum = Math.min(
            minimum,
            (Math.max(back, front) + 0.05) / (Math.min(back, front) + 0.05),
          );
          if (pixels[offset + 3] !== 255) {
            throw new Error("Sky must be opaque");
          }
        }
      }
      expect(minimum).toBeGreaterThanOrEqual(4.5);
    });
  }
  it("retains a visible cue for a one-second fractional rain chance", () => {
    const dry = request("clearsky_day", "dark");
    const shower = {
      ...dry,
      periods: [
        {
          periodStart: dry.startsAt,
          periodEnd: "2026-11-02T14:00:00Z",
          symbol: "clearsky_day",
        },
        {
          periodStart: "2026-11-02T14:00:00Z",
          periodEnd: "2026-11-02T14:00:01Z",
          symbol: "clearsky_day",
          precipitationChance: 0.01,
        },
        {
          periodStart: "2026-11-02T14:00:01Z",
          periodEnd: dry.endsAt,
          symbol: "clearsky_day",
        },
      ],
    };
    const first = renderWeatherPixels(dry),
      second = renderWeatherPixels(shower);
    let changedCuePixels = 0;
    for (let y = 20; y < 38; y++) {
      for (let x = dry.width - 34; x < dry.width - 10; x++) {
        const offset = (y * dry.width + x) * 4;
        if (Math.abs((first[offset] ?? 0) - (second[offset] ?? 0)) >= 8) {
          changedCuePixels++;
        }
      }
    }
    expect(changedCuePixels).toBeGreaterThanOrEqual(30);
  });
  it("keeps uncovered forecast time neutral, without rain or photographed clouds", () => {
    const partial = request("rain", "dark");
    partial.periods = [
      {
        periodStart: partial.startsAt,
        periodEnd: "2026-11-02T12:00:00Z",
        symbol: "rain",
      },
    ];
    const pixels = renderWeatherPixels(partial);
    for (let y = 60; y < 96; y++) {
      for (let x = 100; x < 150; x++) {
        const offset = (y * partial.width + x) * 4;
        expect(Array.from(pixels.subarray(offset, offset + 4))).toEqual([
          28, 28, 30, 255,
        ]);
      }
    }
  });
  it("paints rain and snow from each interval rather than the first wet interval", () => {
    const rain = request("rain", "dark"),
      snow = request("snow", "dark");
    const mixed = {
      ...rain,
      periods: [
        {
          periodStart: rain.startsAt,
          periodEnd: "2026-11-02T14:00:00Z",
          symbol: "rain",
        },
        {
          periodStart: "2026-11-02T14:00:00Z",
          periodEnd: rain.endsAt,
          symbol: "snow",
        },
      ],
    };
    const rainy = renderWeatherPixels(rain),
      snowy = renderWeatherPixels(snow),
      both = renderWeatherPixels(mixed);
    for (let y = 60; y < 96; y++) {
      for (let x = 10; x < 150; x++) {
        if (x > 50 && x < 110) {
          continue;
        }
        const offset = (y * rain.width + x) * 4;
        expect(both.subarray(offset, offset + 4)).toEqual(
          (x < 80 ? rainy : snowy).subarray(offset, offset + 4),
        );
      }
    }
  });
  it("fits the existing PNG contract at maximum size with 24 changing periods", async () => {
    const input = request("rain", "dark");
    input.width = 480;
    input.height = 960;
    input.endsAt = "2026-11-03T10:00:00Z";
    input.periods = Array.from({ length: 24 }, (_, hour) => ({
      periodStart: new Date(
        Date.parse(input.startsAt) + hour * 3_600_000,
      ).toISOString(),
      periodEnd: new Date(
        Date.parse(input.startsAt) + (hour + 1) * 3_600_000,
      ).toISOString(),
      symbol: hour % 2 ? "snow" : "rain",
    }));
    expect(
      weatherArtworkResponse.safeParse(await weatherArtwork(input)).success,
    ).toBe(true);
  });
});
