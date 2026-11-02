import { describe, expect, it, vi } from "vitest";
import { z } from "zod";
import {
  WeatherForecasts,
  type ForecastStorage,
} from "../apps/api/src/weather-forecasts";
import { weatherRequest } from "../packages/domain/src/weather";
import { createApp } from "../apps/api/src/server";
import { workspace } from "./helpers/workspace";
import { voiceSessionConfig } from "../apps/api/src/voice-session-config";
const time = Date.parse("2026-11-02T10:00:00Z");
const query = {
  latitude: 53.341234,
  longitude: -6.255123,
  dateTime: "2026-11-02T11:30:00Z",
  timeZone: "Europe/Dublin",
};
function raw(chance?: number, start = "2026-11-02T11:00:00Z", hours = 1) {
  return {
    geometry: { type: "Point", coordinates: [-6.25, 53.35, 10] },
    properties: {
      meta: {
        updated_at: "2026-11-02T09:00:00Z",
        units: {
          air_temperature: "celsius",
          wind_speed: "m/s",
          precipitation_amount: "mm",
          ...(chance === undefined
            ? {}
            : { probability_of_precipitation: "%" }),
        },
      },
      timeseries: [
        {
          time: start,
          data: {
            instant: { details: { air_temperature: 9.5, wind_speed: 5 } },
            [`next_${hours}_hours`]: {
              summary: { symbol_code: "partlycloudy_day" },
              details: {
                precipitation_amount: 0,
                ...(chance === undefined
                  ? {}
                  : { probability_of_precipitation: chance }),
              },
            },
          },
        },
      ],
    },
  };
}
const headers = {
  Expires: new Date(time + 3_600_000).toUTCString(),
  "Last-Modified": new Date(time - 3_600_000).toUTCString(),
};
describe("Weather provider truth, period selection and caching", () => {
  it("reuses one complete forecast across wider-grid jobs and times after a restart", async () => {
    const values = new Map<string, unknown>();
    const storage: ForecastStorage = {
      read: async (key) => values.get(key),
      reserve: async () => true,
      write: async (key, value) => {
        values.set(key, value);
      },
    };
    const fetcher = vi.fn<typeof fetch>(async () => {
      const data = raw(35);
      data.geometry.coordinates = [-6.1809, 53.37, 10];
      return Response.json(data, { headers });
    });
    const create = () => new WeatherForecasts(fetcher, () => time, storage);
    const first = await create().get({ ...query, areaGrid: "10km-v1" });
    const next = await create().get({
      ...query,
      latitude: 53.4,
      longitude: -6.25,
      dateTime: "2026-11-02T11:45:00Z",
      areaGrid: "10km-v1",
    });
    expect(fetcher).toHaveBeenCalledTimes(1);
    expect(String(fetcher.mock.calls[0]?.[0])).toBe(
      "https://api.met.no/weatherapi/locationforecast/2.0/complete?lat=53.37&lon=-6.1809",
    );
    expect(next.requestedAt).toBe("2026-11-02T11:45:00.000Z");
    expect(next.latitude).toBe(first.latitude);
    expect(next.longitude).toBe(first.longitude);
    expect(next.hasPrecipitationChance).toBe(true);
  });
  it("retains a fractional rain chance even when the legacy percentage rounds to zero", async () => {
    const forecasts = new WeatherForecasts(
      async () => Response.json(raw(0.2), { headers }),
      () => time,
    );
    const report = await forecasts.get(query);
    expect(report.precipitationChance).toBe(0);
    expect(report.hasPrecipitationChance).toBe(true);
  });
  it("shares nearby jobs for at least an hour and restores the area forecast after a restart", async () => {
    let now = time;
    const values = new Map<string, unknown>();
    const attempts = new Map<string, number>();
    const storage: ForecastStorage = {
      read: async (key) => values.get(key),
      reserve: async (key, at) => {
        if (at - (attempts.get(key) ?? 0) < 3_600_000) {
          return false;
        }
        attempts.set(key, at);
        return true;
      },
      write: async (key, value) => {
        values.set(key, value);
      },
    };
    const fetcher = vi.fn<typeof fetch>(async () =>
      Response.json(raw(), {
        headers: { ...headers, Expires: new Date(now + 300_000).toUTCString() },
      }),
    );
    const create = () => new WeatherForecasts(fetcher, () => now, storage);
    const first = await create().get(query);
    expect(Date.parse(first.expiresAt)).toBe(time + 3_600_000);
    now += 600_000;
    await create().get({ ...query, latitude: 53.349, longitude: -6.26 });
    expect(fetcher).toHaveBeenCalledTimes(1);
    now = time + 3_600_001;
    await create().get(query);
    expect(fetcher).toHaveBeenCalledTimes(2);
  });
  it("retains failed-attempt reservations across restarts instead of hammering an area", async () => {
    let attempted = false;
    const storage: ForecastStorage = {
      read: async () => undefined,
      reserve: async () => {
        if (attempted) {
          return false;
        }
        attempted = true;
        return true;
      },
      write: async () => {
        throw new Error("Must not save failed forecasts");
      },
    };
    const fetcher = vi.fn<typeof fetch>(
      async () => new Response("busy", { status: 503 }),
    );
    for (let restart = 0; restart < 2; restart++) {
      await expect(
        new WeatherForecasts(fetcher, () => time, storage).get(query),
      ).rejects.toThrow("unavailable");
    }
    expect(fetcher).toHaveBeenCalledTimes(1);
  });
  it("preserves unknown probability, converts units deterministically and sends no customer details", async () => {
    const fetcher = vi.fn<typeof fetch>(async () =>
      Response.json(raw(), { headers }),
    );
    const forecasts = new WeatherForecasts(fetcher, () => time);
    const report = await forecasts.get(query);
    expect(report.precipitationChance).toBeNull();
    expect(report.hasPrecipitationChance).toBeNull();
    expect(report.precipitationMm).toBe(0);
    expect(report.windKmh).toBe(18);
    expect(report.periodStart).toBe("2026-11-02T11:00:00Z");
    expect(report.periodEnd).toBe("2026-11-02T12:00:00.000Z");
    expect(report.source).toBe("MET Norway");
    expect(String(fetcher.mock.calls[0]?.[0])).toBe(
      "https://api.met.no/weatherapi/locationforecast/2.0/complete?lat=53.35&lon=-6.25",
    );
    expect(fetcher.mock.calls[0]?.[1]?.headers).toMatchObject({
      "User-Agent": expect.stringContaining("Margaret"),
    });
    await forecasts.get({ ...query, dateTime: "2026-11-02T11:45:00Z" });
    expect(fetcher).toHaveBeenCalledTimes(1);
  });
  it("coalesces requests, honors Expires and conditionally revalidates 304 responses", async () => {
    let now = time;
    const fetcher = vi.fn<typeof fetch>(async () =>
      Response.json(raw(66.6), { headers }),
    );
    const forecasts = new WeatherForecasts(fetcher, () => now);
    const [a, b] = await Promise.all([
      forecasts.get(query),
      forecasts.get(query),
    ]);
    expect(fetcher).toHaveBeenCalledTimes(1);
    expect(a).toEqual(b);
    expect(a.precipitationChance).toBe(67);
    now += 3_600_001;
    fetcher.mockImplementation(
      async () =>
        new Response(null, {
          status: 304,
          headers: { Expires: new Date(now + 3_600_000).toUTCString() },
        }),
    );
    await forecasts.get(query);
    expect(fetcher).toHaveBeenCalledTimes(2);
    expect(fetcher.mock.calls[1]?.[1]?.headers).toMatchObject({
      "If-Modified-Since": headers["Last-Modified"],
    });
  });
  it("uses a coarse period honestly and rejects past, distant and uncovered dates without today's substitution", async () => {
    const fetcher = vi.fn<typeof fetch>(async () =>
      Response.json(raw(undefined, "2026-11-08T06:00:00Z", 6), { headers }),
    );
    const forecasts = new WeatherForecasts(fetcher, () => time);
    expect(
      (await forecasts.get({ ...query, dateTime: "2026-11-08T10:30:00Z" }))
        .periodEnd,
    ).toBe("2026-11-08T12:00:00.000Z");
    await expect(forecasts.get(query)).rejects.toThrow("No forecast");
    await expect(
      forecasts.get({ ...query, dateTime: "2026-11-01T11:00:00Z" }),
    ).rejects.toThrow("upcoming");
    await expect(
      forecasts.get({ ...query, dateTime: "2026-11-20T11:00:00Z" }),
    ).rejects.toThrow("closer");
    expect(fetcher).toHaveBeenCalledTimes(1);
  });
  it("rejects malformed values, wrong units and stale data rather than displaying a false icon", async () => {
    for (const response of [
      raw(101),
      { ...raw(), geometry: { type: "Point", coordinates: [0, 0] } },
      {
        properties: { meta: { updated_at: "bad", units: {} }, timeseries: [] },
      },
      raw(undefined, "bad"),
      {
        ...raw(),
        properties: {
          ...raw().properties,
          meta: {
            ...raw().properties.meta,
            updated_at: "2026-10-01T09:00:00Z",
          },
        },
      },
    ]) {
      const forecasts = new WeatherForecasts(
        async () => Response.json(response),
        () => time,
      );
      await expect(forecasts.get(query)).rejects.toThrow("unavailable");
    }
    for (const input of [
      { ...query, latitude: 91 },
      { ...query, longitude: Number.NaN },
      { ...query, timeZone: "invented" },
      { ...query, dateTime: "2026-11-02T11:00:00" },
      { ...query, customer: "leak" },
    ]) {
      expect(weatherRequest.safeParse(input).success).toBe(false);
    }
  });
  it("backs off after provider errors and bounds incoming provider payloads", async () => {
    const provider = vi.fn<typeof fetch>(
      async () => new Response("busy", { status: 429 }),
    );
    const forecasts = new WeatherForecasts(provider, () => time);
    await expect(forecasts.get(query)).rejects.toThrow("unavailable");
    await expect(forecasts.get(query)).rejects.toThrow("unavailable");
    expect(provider).toHaveBeenCalledTimes(1);
    await expect(
      new WeatherForecasts(
        async () => new Response("x".repeat(1_048_577)),
        () => time,
      ).get(query),
    ).rejects.toThrow("unavailable");
  });
});
describe("Optional job times and weather capability", () => {
  it("keeps older voice clients compatible and requires confirmed weather details and review", () => {
    const old = voiceSessionConfig("fixture");
    expect(old.delegation.responses.tools.map((x) => x.name)).toEqual([
      "prepare_job",
    ]);
    const config = voiceSessionConfig("fixture", undefined, true, true);
    expect(
      config.delegation.responses.tools.find((x) => x.name === "get_weather"),
    ).toMatchObject({
      strict: true,
      parameters: {
        additionalProperties: false,
        required: ["customer", "address", "dateTime", "timeZone"],
      },
    });
    expect(config.delegation.responses.tools[0]?.parameters.required).toContain(
      "scheduledAt",
    );
    for (const instructions of [
      config.instructions,
      config.delegation.responses.instructions,
    ]) {
      expect(instructions).toContain("missing percentage is unknown, not zero");
      expect(instructions).toContain("Never automatically reschedule");
      expect(instructions).toContain("explicit review");
    }
  });
  it("authenticates weather requests and keeps schedule writes office-only", async () => {
    const f = await workspace();
    try {
      const forecasts = new WeatherForecasts(
        async () => Response.json(raw()),
        () => time,
      );
      const app = createApp({
        db: f.db,
        local: true,
        env: {},
        publicUrl: "http://localhost",
        authenticate: async () => "local-owner",
        weather: forecasts,
      });
      const request = (body: unknown, extra: Record<string, string> = {}) =>
        app.request("http://localhost/api/weather", {
          method: "POST",
          headers: {
            Authorization: "Bearer fixture",
            "Content-Type": "application/json",
            ...extra,
          },
          body: JSON.stringify(body),
        });
      const response = await request(query);
      expect(response.status).toBe(200);
      expect(response.headers.get("cache-control")).toBe("no-store");
      expect((await request({ ...query, address: "private" })).status).toBe(
        400,
      );
      expect(
        (await request(query, { "X-Business-Id": "other-business" })).status,
      ).toBe(403);
      const anonymous = createApp({
        db: f.db,
        local: true,
        env: {},
        publicUrl: "http://localhost",
        authenticate: async () => null,
        weather: forecasts,
      });
      expect(
        (
          await anonymous.request("http://localhost/api/weather", {
            method: "POST",
            body: JSON.stringify(query),
          })
        ).status,
      ).toBe(401);
      const job = await f.createJob();
      const crew = createApp({
        db: f.db,
        local: true,
        env: {},
        publicUrl: "http://localhost",
        authenticate: async () => "local-owner",
        principal: {
          businessId: "local-business",
          userId: "local-owner",
          role: "crew",
        },
      });
      expect(
        (
          await crew.request(`http://localhost/api/jobs/${job.id}/schedule`, {
            method: "PATCH",
            headers: {
              Authorization: "Bearer fixture",
              "Content-Type": "application/json",
            },
            body: JSON.stringify({
              customerId: job.customer_id,
              contextVersion: 1,
              version: 1,
              scheduledAt: query.dateTime,
              timeZone: query.timeZone,
            }),
          })
        ).status,
      ).toBe(403);
    } finally {
      await f.close();
    }
  });
  it("saves, reloads and clears an exact planned time while rejecting stale customer and job versions", async () => {
    const f = await workspace();
    try {
      const job = await f.createJob();
      const input = {
        customerId: job.customer_id,
        contextVersion: job.context_version,
        version: job.version,
        scheduledAt: "2027-07-05T09:00:00+01:00",
        durationMinutes: 480,
        timeZone: "Europe/Dublin",
      };
      const path = `/api/jobs/${job.id}/schedule`;
      const response = await f.request(path, "PATCH", input);
      expect(response.status).toBe(200);
      const schema = z.object({
        duration_minutes: z.number().nullable(),
        scheduled_at: z.string().nullable(),
        time_zone: z.string(),
        version: z.number(),
      });
      expect(schema.parse(await response.json())).toEqual({
        duration_minutes: 480,
        scheduled_at: "2027-07-05T08:00:00.000Z",
        time_zone: "Europe/Dublin",
        version: 2,
      });
      expect((await f.request(path, "PATCH", input)).status).toBe(409);
      expect(
        (
          await f.request(path, "PATCH", {
            ...input,
            version: 2,
            customerId: "other",
          })
        ).status,
      ).toBe(409);
      expect(
        (
          await f.request(path, "PATCH", {
            ...input,
            version: 2,
            timeZone: "unknown",
          })
        ).status,
      ).toBe(400);
      for (const durationMinutes of [0, -1, 1441, 1.5]) {
        expect(
          (
            await f.request(path, "PATCH", {
              ...input,
              version: 2,
              durationMinutes,
            })
          ).status,
        ).toBe(400);
      }
      const cleared = await f.request(path, "PATCH", {
        ...input,
        version: 2,
        scheduledAt: null,
      });
      const clearedJob = schema.parse(await cleared.json());
      expect(clearedJob.scheduled_at).toBeNull();
      expect(clearedJob.duration_minutes).toBeNull();
      const created = await f.request("/api/jobs", "POST", {
        customer: "Venue",
        title: "Paint",
        scheduledAt: input.scheduledAt,
        durationMinutes: 600,
        timeZone: input.timeZone,
      });
      const createdJob = schema.parse(await created.json());
      expect(createdJob.scheduled_at).toBe("2027-07-05T08:00:00.000Z");
      expect(createdJob.duration_minutes).toBe(600);
    } finally {
      await f.close();
    }
  });
});
