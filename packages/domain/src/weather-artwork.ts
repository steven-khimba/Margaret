import { z } from "zod";
import { plannedTime } from "./schedule";
export const weatherArtworkPeriod = z.object({
  periodStart: plannedTime,
  periodEnd: plannedTime,
  symbol: z.string().min(1).max(80),
  precipitationMm: z.number().finite().nonnegative().nullish(),
  precipitationChance: z.number().min(0).max(100).nullish(),
  hasPrecipitationChance: z.boolean().nullable().optional(),
});
export const weatherArtworkRequest = z
  .object({
    width: z.number().int().min(160).max(480),
    height: z.number().int().min(96).max(960),
    appearance: z.enum(["light", "dark"]),
    startsAt: plannedTime,
    endsAt: plannedTime,
    periods: z.array(weatherArtworkPeriod).min(1).max(25),
  })
  .strict()
  .superRefine((input, ctx) => {
    const duration = Date.parse(input.endsAt) - Date.parse(input.startsAt);
    if (duration <= 0 || duration > 86_400_000) {
      ctx.addIssue({ code: "custom", message: "Invalid work interval" });
    }
    let previous = -Infinity;
    for (const period of input.periods) {
      const from = Date.parse(period.periodStart);
      const until = Date.parse(period.periodEnd);
      if (from < previous || until <= from || until - from > 43_200_000) {
        ctx.addIssue({ code: "custom", message: "Invalid forecast periods" });
      }
      previous = until;
    }
  });
export const weatherArtworkResponse = z.object({
  version: z.literal(1),
  contentType: z.literal("image/png"),
  width: z.number().int().min(160).max(480),
  height: z.number().int().min(96).max(960),
  data: z.string().min(1).max(1_000_000),
});
export type WeatherArtworkRequest = z.infer<typeof weatherArtworkRequest>;
export type WeatherArtworkPeriod = z.infer<typeof weatherArtworkPeriod>;
