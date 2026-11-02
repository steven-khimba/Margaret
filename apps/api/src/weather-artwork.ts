import { z } from "zod";
import rawIcons from "../assets/weather-pixels.json";
import type {
  WeatherArtworkPeriod,
  WeatherArtworkRequest,
} from "../../../packages/domain/src/weather-artwork";
import { encodeWeatherPNG } from "./weather-png";

type Colour = readonly [number, number, number];
type Sky = "clear" | "cloud" | "wet" | "night" | "unknown";
type Scene = { sky: Sky; asset: string | null; wet: boolean; snow: boolean };
type Segment = { from: number; to: number; scene: Scene };
const icons = z.record(z.string(), z.string()).parse(rawIcons);
const decodedIcons = new Map<string, Uint8Array>();
const palette: Record<"light" | "dark", Record<Sky, Colour>> = {
  light: {
    clear: [210, 233, 249],
    cloud: [221, 226, 231],
    wet: [205, 216, 226],
    night: [209, 218, 238],
    unknown: [246, 246, 248],
  },
  dark: {
    clear: [25, 48, 67],
    cloud: [44, 49, 55],
    wet: [49, 61, 75],
    night: [29, 37, 61],
    unknown: [28, 28, 30],
  },
};
const unknown: Scene = { sky: "unknown", asset: null, wet: false, snow: false };
function scene(period: WeatherArtworkPeriod): Scene {
  const code = period.symbol.split("_")[0] ?? "";
  const night = period.symbol.endsWith("_night");
  const wet =
    period.hasPrecipitationChance === true ||
    (period.precipitationChance ?? 0) > 0 ||
    (period.precipitationMm ?? 0) > 0 ||
    /rain|sleet|snow|thunder/.test(code);
  const snow = /sleet|snow/.test(code);
  if (code.includes("thunder")) {
    return { sky: "wet", asset: "thunderstorms-rain", wet, snow };
  }
  if (snow) {
    return {
      sky: "cloud",
      asset: code.includes("sleet") ? "sleet" : "snow",
      wet,
      snow,
    };
  }
  if (wet) {
    const mixed = ["clearsky", "fair", "partlycloudy"].includes(code);
    return {
      sky: "wet",
      asset: mixed ? `partly-cloudy-${night ? "night" : "day"}-rain` : "rain",
      wet,
      snow,
    };
  }
  if (["clearsky", "fair", "partlycloudy"].includes(code)) {
    return {
      sky: night ? "night" : "clear",
      asset: `${code === "partlycloudy" ? "partly-cloudy" : "clear"}-${night ? "night" : "day"}`,
      wet,
      snow,
    };
  }
  if (code === "cloudy" || code === "fog") {
    return {
      sky: "cloud",
      asset: code === "fog" ? "fog" : "overcast",
      wet,
      snow,
    };
  }
  return unknown;
}
export function weatherSegments(input: WeatherArtworkRequest): Segment[] {
  const start = Date.parse(input.startsAt);
  const duration = Date.parse(input.endsAt) - start;
  const segments: Segment[] = [];
  let cursor = 0;
  for (const period of input.periods) {
    const from = Math.max(
      0,
      (Date.parse(period.periodStart) - start) / duration,
    );
    const to = Math.min(1, (Date.parse(period.periodEnd) - start) / duration);
    if (to <= from) {
      continue;
    }
    if (from > cursor) {
      segments.push({ from: cursor, to: from, scene: unknown });
    }
    const next = scene(period);
    const last = segments.at(-1);
    if (
      last?.to === from &&
      last.scene.asset === next.asset &&
      last.scene.sky === next.sky
    ) {
      last.to = to;
    } else {
      segments.push({ from, to, scene: next });
    }
    cursor = to;
  }
  if (cursor < 1) {
    segments.push({ from: cursor, to: 1, scene: unknown });
  }
  return segments;
}
function smooth(value: number) {
  const unit = Math.max(0, Math.min(1, value));
  return unit * unit * (3 - 2 * unit);
}
function weight(segment: Segment, position: number) {
  // Feather the actual interval boundaries; narrow rain intervals retain their own centre.
  const edge = Math.min(0.09, (segment.to - segment.from) * 0.45);
  return (
    smooth((position - segment.from + edge) / (2 * edge)) *
    smooth((segment.to + edge - position) / (2 * edge))
  );
}
function blendPixel(
  pixels: Uint8Array,
  index: number,
  colour: Colour,
  alpha: number,
) {
  for (let channel = 0; channel < 3; channel++) {
    const original = pixels[index + channel] ?? 0;
    pixels[index + channel] = Math.round(
      original + ((colour[channel] ?? 0) - original) * alpha,
    );
  }
}
function paintIcon(
  pixels: Uint8Array,
  input: WeatherArtworkRequest,
  asset: string,
) {
  let source = decodedIcons.get(asset);
  const encoded = icons[asset];
  if (!source && encoded) {
    source = Uint8Array.from(atob(encoded), (value) => value.charCodeAt(0));
    decodedIcons.set(asset, source);
  }
  if (!source) {
    return;
  }
  const size = Math.round(input.width * 0.25);
  const left = input.width - size - 4;
  const top = -8;
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      const outputY = top + y;
      if (outputY < 0 || outputY >= input.height) {
        continue;
      }
      const index =
        (Math.floor((y * 96) / size) * 96 + Math.floor((x * 96) / size)) * 4;
      blendPixel(
        pixels,
        (outputY * input.width + left + x) * 4,
        [source[index] ?? 0, source[index + 1] ?? 0, source[index + 2] ?? 0],
        ((source[index + 3] ?? 0) / 255) * 0.85,
      );
    }
  }
}
export function renderWeatherPixels(input: WeatherArtworkRequest) {
  const segments = weatherSegments(input);
  const colours = palette[input.appearance];
  const pixels = new Uint8Array(input.width * input.height * 4);
  const rain = new Float32Array(input.width * input.height);
  for (let y = 0; y < input.height; y++) {
    // Slightly curved cloud boundaries avoid vertical stripes without moving the periods.
    const drift =
      Math.sin((y / input.height) * 4.2) * 0.018 +
      Math.sin((y / input.height) * 9.1) * 0.007;
    for (let x = 0; x < input.width; x++) {
      const position = Math.max(0, Math.min(1, x / input.width + drift));
      const colour = [0, 0, 0];
      let total = 0;
      let wet = 0;
      for (const segment of segments) {
        const amount = weight(segment, position);
        total += amount;
        if (segment.scene.wet) {
          wet += amount;
        }
        const tint = colours[segment.scene.sky];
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
      rain[y * input.width + x] = wet / Math.max(total, 0.001);
    }
  }
  const wet = segments.find((segment) => segment.scene.wet);
  const rainColour: Colour =
    input.appearance === "dark" ? [148, 184, 209] : [56, 102, 135];
  if (wet) {
    for (let y = 26; y < input.height - 8; y += 46) {
      for (
        let x = 16 + (Math.floor(y / 46) % 2) * 20;
        x < input.width - 4;
        x += 48
      ) {
        const alpha = (rain[y * input.width + x] ?? 0) * 0.32;
        for (let step = 0; step < (wet.scene.snow ? 2 : 9); step++) {
          blendPixel(
            pixels,
            ((y + step) * input.width + x - Math.floor(step / 3)) * 4,
            rainColour,
            alpha,
          );
        }
      }
    }
  }
  // A short rainy interval always has one small legible mark, regardless of its width.
  const asset =
    wet?.scene.asset ??
    segments.find((segment) => segment.scene.asset)?.scene.asset;
  if (asset) {
    paintIcon(pixels, input, asset);
  }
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
