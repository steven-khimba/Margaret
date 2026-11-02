import { Response as ProviderResponse } from "miniflare";
import { expect, it } from "vitest";
import { z } from "zod";
import { cloudflareWorkspace } from "./helpers/cloudflare";

it("persists hourly area forecasts and failed reservations in private Cloudflare storage across eviction", async () => {
  let requests = 0;
  const runtime = await cloudflareWorkspace(async (request) => {
    const url = new URL(request.url);
    expect(url.hostname).toBe("api.met.no");
    requests++;
    if (url.searchParams.get("lat") === "53.4") {
      return new ProviderResponse("busy", { status: 503 });
    }
    const now = Date.now();
    const start = new Date(
      Math.floor(now / 3_600_000) * 3_600_000,
    ).toISOString();
    return new ProviderResponse(
      JSON.stringify({
        geometry: { type: "Point", coordinates: [-6.25, 53.35, 10] },
        properties: {
          meta: {
            updated_at: new Date(now).toISOString(),
            units: {
              air_temperature: "celsius",
              wind_speed: "m/s",
            },
          },
          timeseries: [
            {
              time: start,
              data: {
                instant: { details: { air_temperature: 12, wind_speed: 3 } },
                next_1_hours: {
                  summary: { symbol_code: "cloudy" },
                  details: {},
                },
              },
            },
          ],
        },
      }),
      { headers: { Expires: new Date(now + 300_000).toUTCString() } },
    );
  });
  try {
    const account = await runtime.login();
    const business = z.object({ id: z.string() }).parse(
      await (
        await account.request("/api/businesses", "POST", {
          name: "Weather fixtures",
          country: "IE",
        })
      ).json(),
    ).id;
    const input = {
      latitude: 53.341,
      longitude: -6.255,
      dateTime: new Date().toISOString(),
      timeZone: "Europe/Dublin",
    };
    const get = (body = input) =>
      account.request("/api/weather", "POST", body, business);
    const evict = () =>
      runtime.mf.unsafeEvictDurableObject(
        "margaret-test",
        "BusinessWorkspace",
        { name: business },
      );
    const initial = await get();
    expect(
      initial.status,
      JSON.stringify({ body: await initial.json(), requests }),
    ).toBe(200);
    await evict();
    const reused = await get({ ...input, latitude: 53.349, longitude: -6.26 });
    expect(reused.status).toBe(200);
    const report = z
      .object({ expiresAt: z.string(), latitude: z.number() })
      .parse(await reused.json());
    expect(report.latitude).toBe(53.35);
    expect(Date.parse(report.expiresAt) - Date.now()).toBeGreaterThan(
      3_500_000,
    );
    expect(requests).toBe(1);
    expect((await get({ ...input, latitude: 53.4 })).status).toBe(503);
    await evict();
    expect((await get({ ...input, latitude: 53.4 })).status).toBe(503);
    expect(requests).toBe(2);
  } finally {
    await runtime.close();
  }
}, 60_000);
