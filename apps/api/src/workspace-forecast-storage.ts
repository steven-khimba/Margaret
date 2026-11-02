import type { DurableObjectStorage } from "@cloudflare/workers-types";
import { z } from "zod";
import type { ForecastStorage } from "./weather-forecasts";

const entry = z.object({
  attemptedAt: z.number().finite().nonnegative(),
  forecast: z.unknown().optional(),
});
const hour = 3_600_000;
/** Public area forecasts only, stored inside the business's existing private object. */
export class WorkspaceForecastStorage implements ForecastStorage {
  constructor(private readonly storage: DurableObjectStorage) {}
  async read(key: string): Promise<unknown> {
    return entry.safeParse(await this.storage.get("weather:" + key)).data
      ?.forecast;
  }
  async reserve(key: string, now: number): Promise<boolean> {
    return this.storage.transaction(async (tx) => {
      const name = "weather:" + key;
      const existing = entry.safeParse(await tx.get(name)).data;
      if (existing && now - existing.attemptedAt < hour) {
        return false;
      }
      if (!existing) {
        const entries = await tx.list({ prefix: "weather:", limit: 128 });
        if (entries.size >= 128) {
          const oldest = [...entries].find(([, value]) => {
            const parsed = entry.safeParse(value).data;
            return !parsed || now - parsed.attemptedAt >= hour;
          });
          if (!oldest) {
            return false;
          }
          await tx.delete(oldest[0]);
        }
      }
      await tx.put(name, { ...existing, attemptedAt: now });
      return true;
    });
  }
  async write(key: string, forecast: unknown): Promise<void> {
    await this.storage.transaction(async (tx) => {
      const name = "weather:" + key;
      const existing = entry.parse(await tx.get(name));
      const saved = { attemptedAt: existing.attemptedAt, forecast };
      if (new TextEncoder().encode(JSON.stringify(saved)).length > 120_000) {
        throw new Error("Forecast cache too large");
      }
      await tx.put(name, saved);
    });
  }
}
