import { describe, expect, it } from "vitest";
import sharp from "sharp";
import {
  weatherArtwork,
  renderWeatherPixels,
  weatherSegments,
} from "../apps/api/src/weather-artwork";
import {
  weatherArtworkRequest,
  weatherArtworkResponse,
} from "../packages/domain/src/weather-artwork";
import { workspace } from "./helpers/workspace";

function input() {
  return weatherArtworkRequest.parse({
    width: 480,
    height: 320,
    appearance: "light",
    startsAt: "2026-11-02T10:00:00Z",
    endsAt: "2026-11-02T18:00:00Z",
    periods: Array.from({ length: 8 }, (_, hour) => ({
      periodStart: `2026-11-02T${10 + hour}:00:00Z`,
      periodEnd: `2026-11-02T${11 + hour}:00:00Z`,
      symbol: "clearsky_day",
      precipitationChance: hour === 4 ? 0.2 : null,
      precipitationMm: 0,
    })),
  });
}
describe("Shared weather artwork", () => {
  it("produces a standard deterministic PNG from fractional rain, with feathered boundaries", async () => {
    const request = input();
    const segments = weatherSegments(request);
    expect(segments).toHaveLength(3);
    expect(segments[1]).toMatchObject({
      from: 0.5,
      to: 0.625,
      scene: { wet: true },
    });
    const result = weatherArtworkResponse.parse(await weatherArtwork(request));
    const png = Buffer.from(result.data, "base64");
    const decoded = await sharp(png)
      .ensureAlpha()
      .raw()
      .toBuffer({ resolveWithObject: true });
    expect(decoded.info).toMatchObject({
      width: 480,
      height: 320,
      channels: 4,
    });
    expect(decoded.data).toEqual(Buffer.from(renderWeatherPixels(request)));
    // Compare the local average against the same photographed sky under each
    // condition. Cloud texture can have sharp edges; the forecast blend cannot.
    const clear = renderWeatherPixels({
      ...request,
      periods: request.periods.map((period) => ({
        ...period,
        precipitationChance: 0,
      })),
    });
    const rainy = renderWeatherPixels({
      ...request,
      periods: request.periods.map((period) => ({
        ...period,
        precipitationChance: 1,
      })),
    });
    const average = (pixels: Uint8Array, x: number) => {
      let sum = 0;
      for (let y = 140; y < 165; y++) {
        for (let column = x - 3; column <= x + 3; column++) {
          sum += pixels[(y * 480 + column) * 4] ?? 0;
        }
      }
      return sum / 175;
    };
    const ratios: number[] = [];
    for (let x = 210; x < 270; x++) {
      ratios.push(
        (average(decoded.data, x) - average(clear, x)) /
          (average(rainy, x) - average(clear, x)),
      );
    }
    expect(ratios[0]).toBeLessThan(0.1);
    expect(ratios.at(-1)).toBeGreaterThan(0.8);
    for (let index = 1; index < ratios.length; index++) {
      expect(
        Math.abs((ratios[index] ?? 0) - (ratios[index - 1] ?? 0)),
      ).toBeLessThan(0.05);
    }
    expect((await weatherArtwork(request)).data).toBe(result.data);
    expect(
      (await weatherArtwork({ ...request, appearance: "dark" })).data,
    ).not.toBe(result.data);
  });
  it("keeps known rain and marks uncovered time as unknown", () => {
    const request = input();
    request.periods = request.periods.slice(0, 5);
    expect(weatherSegments(request).at(-1)).toMatchObject({
      from: 0.625,
      to: 1,
      scene: { sky: "unknown" },
    });
    expect(weatherSegments(request).some((segment) => segment.scene.wet)).toBe(
      true,
    );
    const first = request.periods[0];
    if (!first) {
      throw new Error("Fixture missing");
    }
    first.precipitationChance = 0;
    first.hasPrecipitationChance = true;
    expect(weatherSegments(request)[0]?.scene.wet).toBe(true);
  });
  it("bounds dimensions and periods without accepting markup or external asset URLs", () => {
    const request = input();
    expect(
      weatherArtworkRequest.safeParse({ ...request, width: 4000 }).success,
    ).toBe(false);
    expect(
      weatherArtworkRequest.safeParse({ ...request, height: 4000 }).success,
    ).toBe(false);
    expect(
      weatherArtworkRequest.safeParse({
        ...request,
        periods: Array(26).fill(request.periods[0]),
      }).success,
    ).toBe(false);
    expect(
      weatherArtworkRequest.safeParse({ ...request, svg: "<svg/>" }).success,
    ).toBe(false);
    expect(
      weatherArtworkRequest.safeParse({
        ...request,
        periods: [...request.periods].reverse(),
      }).success,
    ).toBe(false);
    expect(
      weatherArtworkRequest.safeParse({ ...request, endsAt: request.startsAt })
        .success,
    ).toBe(false);
  });
  it("serves the shared image through the authenticated business API", async () => {
    const fixture = await workspace();
    try {
      const response = await fixture.request(
        "/api/weather/background",
        "POST",
        input(),
      );
      expect(response.status).toBe(200);
      expect(response.headers.get("Cache-Control")).toBe("no-store");
      const rendered = weatherArtworkResponse.parse(await response.json());
      expect(rendered.data).toBe((await weatherArtwork(input())).data);
      const denied = await fixture.request(
        "/api/weather/background",
        "POST",
        input(),
        { "X-Business-Id": "other-business" },
      );
      expect(denied.status).toBe(403);
      const invalid = await fixture.request("/api/weather/background", "POST", {
        ...input(),
        height: 5000,
      });
      expect(invalid.status).toBe(400);
    } finally {
      await fixture.close();
    }
  });
});
