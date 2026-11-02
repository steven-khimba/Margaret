import type { WeatherArtworkRequest } from "../../../packages/domain/src/weather-artwork";
import { blendWeatherPixel, type Colour } from "./weather-colour";
import type { WeatherScene, WeatherSegment } from "./weather-scenes";
import { smooth } from "./weather-scenes";

export function precipitationStrength(scene: WeatherScene) {
  // Symbol categories are authoritative. Millimetres cover different provider
  // intervals, so they must not be treated as an hourly intensity measurement.
  switch (scene.intensity) {
    case "light":
      return 0.38;
    case "moderate":
      return 0.85;
    case "heavy":
      return 1.65;
    case "unspecified":
      return 0.16;
    case "none":
      return 0;
  }
}
type Fields = { rain: Float32Array; snow: Float32Array; thunder: Float32Array };
export function paintPrecipitation(
  pixels: Uint8Array,
  input: WeatherArtworkRequest,
  fields: Fields,
  segments: WeatherSegment[],
) {
  let seed = 713;
  const random = () => {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    return seed / 4294967296;
  };
  const { width, height } = input;
  const colour: Colour =
    input.appearance === "dark" ? [72, 84, 96] : [152, 169, 181];
  const snowColour: Colour =
    input.appearance === "dark" ? [74, 85, 97] : [250, 252, 255];
  const dot = (
    x: number,
    y: number,
    alpha: number,
    field: Float32Array,
    threshold: number,
    tint: Colour,
  ) => {
    if (x < 0 || y < 0 || x >= width || y >= height) {
      return;
    }
    const pixel = y * width + x;
    const strength = field[pixel] ?? 0;
    if (strength <= threshold) {
      return;
    }
    // Feather the outer edge rather than snapping a whole particle into a dry period.
    blendWeatherPixel(
      pixels,
      pixel * 4,
      tint,
      alpha * Math.min(1, (strength - threshold) * 8),
    );
  };
  for (let stroke = 0; stroke < (width * height) / 85; stroke++) {
    const x = Math.floor(random() * width),
      y = Math.floor(random() * height);
    const length = Math.floor(8 + random() * 34);
    const threshold = random() * 1.8;
    const opacity =
      (0.12 + random() * 0.18) * (0.18 + 0.82 * smooth(x / width));
    for (let step = 0; step < length; step++) {
      dot(
        x - Math.floor(step * 0.16),
        y + step,
        opacity * Math.sin((Math.PI * step) / length),
        fields.rain,
        threshold,
        colour,
      );
    }
  }
  for (let flake = 0; flake < (width * height) / 130; flake++) {
    const x = Math.floor(random() * width),
      y = Math.floor(random() * height);
    const threshold = random() * 1.8;
    dot(x, y, 0.8, fields.snow, threshold, snowColour);
    dot(x + 1, y, 0.35, fields.snow, threshold, snowColour);
    dot(x, y + 1, 0.35, fields.snow, threshold, snowColour);
  }
  for (const segment of segments.filter((item) => item.scene.thunder)) {
    const span = (segment.to - segment.from) * width;
    if (span < 28) {
      // A subpixel thunder period still keeps its trailing risk cue.
      for (let step = 0; step < 24; step++) {
        const x = width - 48 - Math.floor(step * 0.3) + (step >= 12 ? 5 : 0);
        blendWeatherPixel(pixels, ((18 + step) * width + x) * 4, colour, 0.75);
      }
      continue;
    }
    const anchor = Math.min(
      width - 12,
      (segment.from + (segment.to - segment.from) * 0.85) * width,
    );
    const points = [
      [0, 12],
      [-10, 30],
      [-4, 28],
      [-17, 55],
    ] as const;
    for (let index = 1; index < points.length; index++) {
      const first = points[index - 1],
        last = points[index];
      if (!first || !last) {
        continue;
      }
      const steps = Math.max(
        Math.abs(last[0] - first[0]),
        Math.abs(last[1] - first[1]),
      );
      for (let step = 0; step <= steps; step++) {
        dot(
          Math.round(anchor + first[0] + ((last[0] - first[0]) * step) / steps),
          Math.round(first[1] + ((last[1] - first[1]) * step) / steps),
          0.75,
          fields.thunder,
          0,
          colour,
        );
      }
    }
  }
  // Small cues keep even subpixel precipitation intervals perceptible.
  const wet = segments.filter((segment) => segment.scene.wet);
  if (
    wet.some((segment) =>
      ["rain", "sleet"].includes(segment.scene.precipitation),
    )
  ) {
    for (let mark = 0; mark < 3; mark++) {
      for (let step = 0; step < 13; step++) {
        const x = width - 31 + mark * 8 - Math.floor(step / 4),
          y = 20 + (mark % 2) * 5 + step;
        blendWeatherPixel(pixels, (y * width + x) * 4, colour, 0.7);
      }
    }
  }
  if (
    wet.some((segment) =>
      ["snow", "sleet"].includes(segment.scene.precipitation),
    )
  ) {
    for (let mark = 0; mark < 3; mark++) {
      const x = width - 30 + mark * 8,
        y = 43 + (mark % 2) * 5;
      for (const [dx, dy] of [
        [0, 0],
        [1, 0],
        [-1, 0],
        [0, 1],
        [0, -1],
      ]) {
        blendWeatherPixel(
          pixels,
          ((y + (dy ?? 0)) * width + x + (dx ?? 0)) * 4,
          colour,
          0.7,
        );
      }
    }
  }
}
