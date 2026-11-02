import { afterAll, beforeAll, expect, it } from "vitest";
import { z } from "zod";
import sharp from "sharp";
import { cloudflareWorkspace } from "./helpers/cloudflare";
import { renderWeatherPixels } from "../apps/api/src/weather-artwork";
import {
  weatherArtworkRequest,
  weatherArtworkResponse,
} from "../packages/domain/src/weather-artwork";

let runtime: Awaited<ReturnType<typeof cloudflareWorkspace>>;
beforeAll(async () => {
  runtime = await cloudflareWorkspace();
}, 60000);
afterAll(async () => {
  if (runtime) {
    await runtime.close();
  }
});

it("serves the new weather PNG through workerd using the existing native request contract", async () => {
  const owner = await runtime.login();
  const created = await owner.request("/api/businesses", "POST", {
    name: "Weather renderer fixture",
    country: "IE",
  });
  expect(created.status).toBe(201);
  const business = z.object({ id: z.string() }).parse(await created.json()).id;
  const start = Date.parse("2026-11-02T08:00:00Z");
  const input = weatherArtworkRequest.parse({
    width: 480,
    height: 960,
    appearance: "dark",
    startsAt: new Date(start).toISOString(),
    endsAt: new Date(start + 24 * 3600000).toISOString(),
    periods: Array.from({ length: 24 }, (_, hour) => ({
      periodStart: new Date(start + hour * 3600000).toISOString(),
      periodEnd: new Date(start + (hour + 1) * 3600000).toISOString(),
      symbol: hour % 2 ? "rain" : "clearsky_day",
    })),
  });
  const response = await owner.request(
    "/api/weather/background",
    "POST",
    input,
    business,
  );
  expect(response.status).toBe(200);
  expect(response.headers.get("Cache-Control")).toBe("no-store");
  const image = weatherArtworkResponse.parse(await response.json());
  expect(image).toMatchObject({ width: input.width, height: input.height });
  // Node and workerd use different PNG compression streams; compare decoded pixels.
  const pixels = await sharp(Buffer.from(image.data, "base64"))
    .raw()
    .toBuffer();
  expect(pixels).toEqual(Buffer.from(renderWeatherPixels(input)));
  expect(
    (
      await runtime.mf.dispatchFetch(
        runtime.origin + "/api/weather/background",
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            Origin: runtime.origin,
          },
          body: JSON.stringify(input),
        },
      )
    ).status,
  ).toBe(401);
}, 30000);
