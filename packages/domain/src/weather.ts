import { z } from "zod";
import { plannedTime, timeZone } from "./schedule";
export const weatherRequest = z
  .object({
    latitude: z.number().finite().min(-90).max(90),
    longitude: z.number().finite().min(-180).max(180),
    dateTime: plannedTime,
    timeZone,
    areaGrid: z.literal("10km-v1").optional(),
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

/** Approximately 10 km cells in both directions, with stable latitude bands. */
export function forecastArea(
  input: Pick<WeatherRequest, "latitude" | "longitude" | "areaGrid">,
) {
  // Installed clients validate the original 0.05-degree grid.
  if (input.areaGrid === "10km-v1") {
    const latitude = Math.round((input.latitude * 100) / 9) * 0.09;
    const columns = Math.max(
      1,
      Math.round((40_030.2 * Math.cos((latitude * Math.PI) / 180)) / 10),
    );
    const point =
      (Math.round((input.longitude * columns) / 360) * 360) / columns;
    const longitude = ((((point + 180) % 360) + 360) % 360) - 180;
    const rounded = (value: number) => Math.round(value * 10_000) / 10_000;
    return { latitude: rounded(latitude), longitude: rounded(longitude) };
  }
  return {
    latitude: Math.round(input.latitude * 20) / 20,
    longitude: Math.round(input.longitude * 20) / 20,
  };
}
