import { z } from "zod";
import { plannedTime, timeZone } from "./schedule";
export const weatherRequest = z
  .object({
    latitude: z.number().finite().min(-90).max(90),
    longitude: z.number().finite().min(-180).max(180),
    dateTime: plannedTime,
    timeZone,
  })
  .strict();
export const weatherForecast = z.object({
  requestedAt: plannedTime,
  timeZone,
  latitude: z.number(),
  longitude: z.number(),
  periodStart: plannedTime,
  periodEnd: plannedTime,
  updatedAt: plannedTime,
  fetchedAt: plannedTime,
  expiresAt: plannedTime,
  symbol: z.string().min(1).max(80),
  temperatureC: z.number().finite(),
  windKmh: z.number().finite().nonnegative(),
  precipitationMm: z.number().finite().nonnegative().nullable(),
  precipitationChance: z.number().int().min(0).max(100).nullable(),
  hasPrecipitationChance: z.boolean().nullable().optional(),
  source: z.literal("MET Norway"),
  sourceURL: z.literal("https://www.met.no/"),
  licenceURL: z.literal("https://creativecommons.org/licenses/by/4.0/"),
});
export type WeatherRequest = z.infer<typeof weatherRequest>;
export type WeatherForecast = z.infer<typeof weatherForecast>;

/** Stable area cells approximately 5 km north/south, shared by nearby jobs. */
export function forecastArea(
  input: Pick<WeatherRequest, "latitude" | "longitude">,
) {
  return {
    latitude: Math.round(input.latitude * 20) / 20,
    longitude: Math.round(input.longitude * 20) / 20,
  };
}
