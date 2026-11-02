import { expect, it } from "vitest";
import { z } from "zod";
import { cloudflareWorkspace } from "./helpers/cloudflare";
import sharp from "sharp";
import {
  weatherArtworkRequest,
  weatherArtworkResponse,
} from "../packages/domain/src/weather-artwork";
import { renderWeatherPixels } from "../apps/api/src/weather-artwork";

it("adds a work duration to an existing private workspace without resetting its jobs", async () => {
  const runtime = await cloudflareWorkspace();
  try {
    const owner = await runtime.login();
    const business = z.object({ id: z.string() }).parse(
      await (
        await owner.request("/api/businesses", "POST", {
          name: "Weather fixture",
          country: "IE",
        })
      ).json(),
    ).id;
    const request = (path: string, method = "GET", body?: unknown) =>
      owner.request(path, method, body, business);
    const job = z
      .object({
        id: z.string(),
        customer_id: z.string(),
        context_version: z.number(),
      })
      .parse(
        await (
          await request("/api/jobs", "POST", {
            customer: "Venue",
            title: "Repair patio",
            trade: "painting",
          })
        ).json(),
      );
    const storage = await runtime.mf.unsafeGetDurableObjectStorage(
      "margaret-test",
      "BusinessWorkspace",
      { name: business },
    );
    await storage.exec("ALTER TABLE jobs DROP COLUMN duration_minutes");
    const response = await request(`/api/jobs/${job.id}/schedule`, "PATCH", {
      customerId: job.customer_id,
      contextVersion: job.context_version,
      version: 1,
      scheduledAt: "2026-11-05T09:00:00Z",
      timeZone: "Europe/Dublin",
      durationMinutes: 480,
    });
    expect(response.status).toBe(200);
    const schema = z.object({
      id: z.string(),
      title: z.string(),
      customer_id: z.string(),
      duration_minutes: z.number(),
    });
    expect(schema.parse(await response.json())).toEqual({
      id: job.id,
      title: "Repair patio",
      customer_id: job.customer_id,
      duration_minutes: 480,
    });
    // Reopening the workspace is idempotent and keeps the duration and existing record.
    expect(
      schema.parse(await (await request(`/api/jobs/${job.id}`)).json())
        .duration_minutes,
    ).toBe(480);
    // The private Cloudflare runtime produces the same pixels as the local renderer.
    const artworkRequest = weatherArtworkRequest.parse({
      width: 160,
      height: 96,
      appearance: "light",
      startsAt: "2026-11-05T09:00:00Z",
      endsAt: "2026-11-05T10:00:00Z",
      periods: [
        {
          periodStart: "2026-11-05T09:00:00Z",
          periodEnd: "2026-11-05T10:00:00Z",
          symbol: "clearsky_day",
          precipitationChance: 0,
          hasPrecipitationChance: true,
        },
      ],
    });
    const imageResponse = await request(
      "/api/weather/background",
      "POST",
      artworkRequest,
    );
    expect(imageResponse.status).toBe(200);
    const artwork = weatherArtworkResponse.parse(await imageResponse.json());
    const pixels = await sharp(Buffer.from(artwork.data, "base64"))
      .ensureAlpha()
      .raw()
      .toBuffer();
    expect(pixels).toEqual(Buffer.from(renderWeatherPixels(artworkRequest)));
  } finally {
    await runtime.close();
  }
});
