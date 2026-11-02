import { z } from "zod";
import {
  weatherForecast,
  forecastArea,
  type WeatherRequest,
  type WeatherForecast,
} from "../../../packages/domain/src/weather";
import { fail } from "./http-error";
const period = z.object({
  summary: z.object({
    symbol_code: z
      .string()
      .min(1)
      .max(80)
      .regex(/^[a-z0-9_]+$/),
  }),
  details: z.object({
    precipitation_amount: z.number().finite().nonnegative().optional(),
    probability_of_precipitation: z
      .number()
      .finite()
      .min(0)
      .max(100)
      .optional(),
  }),
});
const forecastData = z.object({
  geometry: z.object({
    type: z.literal("Point"),
    coordinates: z.array(z.number().finite()).min(2).max(3),
  }),
  properties: z.object({
    meta: z.object({
      updated_at: z.iso.datetime(),
      units: z.object({
        air_temperature: z.literal("celsius"),
        wind_speed: z.literal("m/s"),
        precipitation_amount: z.literal("mm").optional(),
        probability_of_precipitation: z.literal("%").optional(),
      }),
    }),
    timeseries: z
      .array(
        z.object({
          time: z.iso.datetime(),
          data: z.object({
            instant: z.object({
              details: z.object({
                air_temperature: z.number().finite().min(-100).max(100),
                wind_speed: z.number().finite().min(0).max(200),
              }),
            }),
            next_1_hours: period.optional(),
            next_6_hours: period.optional(),
            next_12_hours: period.optional(),
          }),
        }),
      )
      .max(400),
  }),
});
type ForecastData = z.infer<typeof forecastData>;
type Cached = {
  data: ForecastData;
  expires: number;
  modified: string | null;
  fetched: number;
};
const cachedForecast = z.object({
  data: forecastData,
  expires: z.number().finite().nonnegative(),
  modified: z.string().max(256).nullable(),
  fetched: z.number().finite().nonnegative(),
});
export interface ForecastStorage {
  read(key: string): Promise<unknown>;
  reserve(key: string, now: number): Promise<boolean>;
  write(key: string, value: unknown): Promise<void>;
}
async function boundedJSON(response: Response): Promise<unknown> {
  const reader = response.body?.getReader();
  if (!reader) {
    throw new Error("Missing forecast");
  }
  const chunks: Uint8Array[] = [];
  let length = 0;
  try {
    for (;;) {
      const item = await reader.read();
      if (item.done) {
        break;
      }
      length += item.value.byteLength;
      if (length > 1_048_576) {
        await reader.cancel();
        throw new Error("Forecast too large");
      }
      chunks.push(item.value);
    }
  } finally {
    reader.releaseLock();
  }
  const bytes = new Uint8Array(length);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  const result: unknown = JSON.parse(new TextDecoder().decode(bytes));
  return result;
}
/** Cache contains public grid forecasts only: no customer names, job IDs or addresses. */
export class WeatherForecasts {
  private readonly cache = new Map<string, Cached>();
  private readonly pending = new Map<string, Promise<Cached>>();
  private retryAfter = 0;
  private nextStart = 0;
  constructor(
    private readonly provider: typeof fetch = (input, init) =>
      fetch(input, init),
    private readonly now: () => number = Date.now,
    private readonly storage?: ForecastStorage,
  ) {}
  async get(input: WeatherRequest): Promise<WeatherForecast> {
    const at = Date.parse(input.dateTime),
      now = this.now();
    if (at < now - 900_000) {
      fail(400, "Forecasts are only available for upcoming times.");
    }
    if (at > now + 10 * 86_400_000) {
      fail(400, "The forecast will be available closer to the job date.");
    }
    const { latitude, longitude } = forecastArea(input);
    const key = `${latitude},${longitude}`;
    let cached = this.cache.get(key);
    if (!cached && this.storage) {
      const saved = cachedForecast.safeParse(await this.storage.read(key));
      if (saved.success) {
        cached = saved.data;
        this.remember(key, cached);
      }
    }
    if (!cached || cached.expires <= now) {
      let loading = this.pending.get(key);
      if (!loading) {
        if (this.pending.size >= 8 || now < this.retryAfter) {
          fail(503, "Weather is temporarily unavailable. Try again shortly.");
        }
        loading = this.load(key, latitude, longitude, cached).finally(() =>
          this.pending.delete(key),
        );
        this.pending.set(key, loading);
      }
      cached = await loading;
    }
    if (
      now - Date.parse(cached.data.properties.meta.updated_at) >
      18 * 3_600_000
    ) {
      fail(503, "The forecast is out of date. Try again later.");
    }
    for (const point of [...cached.data.properties.timeseries]
      .sort((a, b) => Date.parse(a.time) - Date.parse(b.time))
      .reverse()) {
      const start = Date.parse(point.time);
      const selected = point.data.next_1_hours
        ? { hours: 1, value: point.data.next_1_hours }
        : point.data.next_6_hours
          ? { hours: 6, value: point.data.next_6_hours }
          : point.data.next_12_hours
            ? { hours: 12, value: point.data.next_12_hours }
            : null;
      if (!selected || start > at || at >= start + selected.hours * 3_600_000) {
        continue;
      }
      const instant = point.data.instant.details;
      return weatherForecast.parse({
        requestedAt: new Date(at).toISOString(),
        timeZone: input.timeZone,
        latitude,
        longitude,
        periodStart: point.time,
        periodEnd: new Date(start + selected.hours * 3_600_000).toISOString(),
        updatedAt: cached.data.properties.meta.updated_at,
        fetchedAt: new Date(cached.fetched).toISOString(),
        expiresAt: new Date(cached.expires).toISOString(),
        symbol: selected.value.summary.symbol_code,
        temperatureC: instant.air_temperature,
        windKmh: Math.round(instant.wind_speed * 36) / 10,
        precipitationMm:
          cached.data.properties.meta.units.precipitation_amount === "mm"
            ? (selected.value.details.precipitation_amount ?? null)
            : null,
        precipitationChance:
          selected.value.details.probability_of_precipitation === undefined ||
          cached.data.properties.meta.units.probability_of_precipitation !== "%"
            ? null
            : Math.round(selected.value.details.probability_of_precipitation),
        hasPrecipitationChance:
          selected.value.details.probability_of_precipitation === undefined ||
          cached.data.properties.meta.units.probability_of_precipitation !== "%"
            ? null
            : selected.value.details.probability_of_precipitation > 0,
        source: "MET Norway",
        sourceURL: "https://www.met.no/",
        licenceURL: "https://creativecommons.org/licenses/by/4.0/",
      });
    }
    fail(400, "No forecast is available for that time yet.");
  }
  private async load(
    key: string,
    latitude: number,
    longitude: number,
    previous: Cached | undefined,
  ): Promise<Cached> {
    try {
      if (this.storage && !(await this.storage.reserve(key, this.now()))) {
        throw new Error("Area already requested this hour");
      }
      const start = Math.max(this.now(), this.nextStart);
      this.nextStart = start + 300;
      const delay = start - this.now();
      if (delay > 0) {
        await new Promise<void>((resolve) => setTimeout(resolve, delay));
      }
      if (this.now() < this.retryAfter) {
        throw new Error("Provider backoff");
      }
      const response = await this.provider(
        `https://api.met.no/weatherapi/locationforecast/2.0/complete?lat=${latitude}&lon=${longitude}`,
        {
          headers: {
            "User-Agent": "Margaret/0.1 (https://margaret.khimba.ai)",
            Accept: "application/json",
            ...(previous?.modified
              ? { "If-Modified-Since": previous.modified }
              : {}),
          },
          signal: AbortSignal.timeout(10_000),
          redirect: "manual",
        },
      );
      if (response.status === 429 || response.status === 503) {
        const retry = response.headers.get("Retry-After");
        const seconds = retry === null ? Number.NaN : Number(retry);
        const until =
          Number.isFinite(seconds) && seconds > 0
            ? this.now() + seconds * 1000
            : Date.parse(retry ?? "");
        this.retryAfter = Math.max(
          this.now() + 60_000,
          Number.isFinite(until) ? until : 0,
        );
        throw new Error("Provider busy");
      }
      if (!response.ok && response.status !== 304) {
        throw new Error("Weather unavailable");
      }
      const data =
        response.status === 304 && previous
          ? previous.data
          : forecastData.parse(await boundedJSON(response));
      const [returnedLongitude, returnedLatitude] = data.geometry.coordinates;
      if (
        returnedLatitude === undefined ||
        returnedLongitude === undefined ||
        Math.abs(returnedLatitude - latitude) > 0.001 ||
        Math.abs(returnedLongitude - longitude) > 0.001
      ) {
        throw new Error("Forecast location mismatch");
      }
      const now = this.now();
      const update = Date.parse(data.properties.meta.updated_at);
      if (update > now + 300_000 || now - update > 18 * 3_600_000) {
        throw new Error("Outdated forecast");
      }
      const expiry = Date.parse(response.headers.get("Expires") ?? "");
      const cached = {
        data,
        fetched: now,
        expires: Math.min(
          update + 18 * 3_600_000,
          Math.max(now + 3_600_000, Number.isFinite(expiry) ? expiry : 0),
        ),
        modified:
          response.headers.get("Last-Modified") ?? previous?.modified ?? null,
      };
      await this.storage?.write(key, cached);
      this.remember(key, cached);
      return cached;
    } catch {
      this.retryAfter = Math.max(this.retryAfter, this.now() + 10_000);
      fail(503, "Weather is temporarily unavailable. Try again shortly.");
    }
  }
  private remember(key: string, cached: Cached) {
    this.cache.delete(key);
    if (this.cache.size >= 128) {
      const first = this.cache.keys().next().value;
      if (first !== undefined) {
        this.cache.delete(first);
      }
    }
    this.cache.set(key, cached);
  }
}
