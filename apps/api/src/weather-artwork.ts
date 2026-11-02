import type { WeatherArtworkRequest } from "../../../packages/domain/src/weather-artwork";
import { encodeWeatherPNG } from "./weather-png";
import { atmosphereColour, cloudLuminance } from "./weather-atmosphere";
import {
  paintPrecipitation,
  precipitationStrength,
} from "./weather-precipitation";
import { weatherSegments, weatherWeight } from "./weather-scenes";
export { weatherSegments } from "./weather-scenes";

export function renderWeatherPixels(input: WeatherArtworkRequest) {
  const segments = weatherSegments(input);
  const layers = segments.map((segment) => ({
    ...segment,
    strength: precipitationStrength(segment.scene),
  }));
  const pixels = new Uint8Array(input.width * input.height * 4);
  const rain = new Float32Array(input.width * input.height),
    snow = new Float32Array(input.width * input.height),
    thunder = new Float32Array(input.width * input.height);
  for (let y = 0; y < input.height; y++) {
    const drift =
      Math.sin((y / input.height) * 4.2) * 0.018 +
      Math.sin((y / input.height) * 9.1) * 0.007;
    for (let x = 0; x < input.width; x++) {
      const position = Math.max(0, Math.min(1, x / input.width + drift));
      const light = cloudLuminance(x, y, input.width, input.height);
      const colour = [0, 0, 0];
      let total = 0,
        rainWeight = 0,
        snowWeight = 0,
        thunderWeight = 0;
      for (const segment of layers) {
        const amount = weatherWeight(segment, position);
        if (amount === 0) {
          continue;
        }
        total += amount;
        if (segment.scene.thunder) {
          thunderWeight += amount;
        }
        if (segment.scene.wet) {
          const patch = segment.scene.showers
            ? 0.28 +
              0.72 * Math.pow(Math.sin((x / input.width) * 9 + light * 2), 2)
            : 1;
          const strength = amount * segment.strength * patch;
          if (["snow", "sleet"].includes(segment.scene.precipitation)) {
            snowWeight += strength;
          }
          if (["rain", "sleet"].includes(segment.scene.precipitation)) {
            rainWeight += strength;
          }
        }
        const tint = atmosphereColour(
          segment.scene,
          light,
          x,
          y,
          input.width,
          input.appearance,
        );
        for (let channel = 0; channel < 3; channel++) {
          colour[channel] =
            (colour[channel] ?? 0) + (tint[channel] ?? 0) * amount;
        }
      }
      const index = (y * input.width + x) * 4;
      for (let channel = 0; channel < 3; channel++) {
        pixels[index + channel] = Math.round(
          (colour[channel] ?? 0) / Math.max(total, 0.001),
        );
      }
      pixels[index + 3] = 255;
      rain[y * input.width + x] = rainWeight / Math.max(total, 0.001);
      snow[y * input.width + x] = snowWeight / Math.max(total, 0.001);
      thunder[y * input.width + x] = thunderWeight / Math.max(total, 0.001);
    }
  }
  paintPrecipitation(pixels, input, { rain, snow, thunder }, segments);
  return pixels;
}
const pending = new Map<string, Promise<string>>();
export async function weatherArtwork(input: WeatherArtworkRequest) {
  const key = JSON.stringify(input);
  let image = pending.get(key);
  if (!image) {
    image = (async () => {
      const png = await encodeWeatherPNG(
        input.width,
        input.height,
        renderWeatherPixels(input),
      );
      let binary = "";
      for (const byte of png) {
        binary += String.fromCharCode(byte);
      }
      return btoa(binary);
    })();
    pending.set(key, image);
    if (pending.size > 24) {
      const oldest = pending.keys().next().value;
      if (oldest !== undefined) {
        pending.delete(oldest);
      }
    }
  }
  try {
    return {
      version: 1 as const,
      contentType: "image/png" as const,
      width: input.width,
      height: input.height,
      data: await image,
    };
  } catch (error) {
    if (pending.get(key) === image) {
      pending.delete(key);
    }
    throw error;
  }
}
