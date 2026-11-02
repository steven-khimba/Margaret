import { weatherRequest } from "../../../packages/domain/src/weather";
import { WeatherForecasts } from "./weather-forecasts";
import type { Services } from "./context";
import { weatherArtworkRequest } from "../../../packages/domain/src/weather-artwork";
import { weatherArtwork } from "./weather-artwork";
const sharedForecasts = new WeatherForecasts();
export function registerWeather({ app, config }: Services) {
  app.post("/api/weather/background", async (c) => {
    const input = weatherArtworkRequest.parse(await c.req.json());
    c.header("Cache-Control", "no-store");
    return c.json(await weatherArtwork(input));
  });
  app.post("/api/weather", async (c) => {
    const input = weatherRequest.parse(await c.req.json());
    c.header("Cache-Control", "no-store");
    return c.json(await (config.weather ?? sharedForecasts).get(input));
  });
}
