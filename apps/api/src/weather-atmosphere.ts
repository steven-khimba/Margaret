import { z } from "zod";
import rawTexture from "../assets/weather-atmosphere.json";
import type { WeatherScene } from "./weather-scenes";
import { smooth } from "./weather-scenes";
import { weatherLight } from "./weather-light";
import { mixWeatherColour as mix, type Colour } from "./weather-colour";

const texture = z
  .object({
    width: z.literal(480),
    height: z.literal(320),
    pixels: z.string().length(204800),
  })
  .parse(rawTexture);
const cloudPixels = Uint8Array.from(atob(texture.pixels), (value) =>
  value.charCodeAt(0),
);
if (cloudPixels.length !== texture.width * texture.height) {
  throw new Error("Invalid bundled weather texture");
}

export function cloudLuminance(
  x: number,
  y: number,
  width: number,
  height: number,
) {
  // Tall Dynamic Type cards extend the lower sky rather than stretching the clouds.
  const sx = (x / Math.max(1, width - 1)) * (texture.width - 1);
  const sy =
    Math.min(1, y / Math.min(height - 1, width * 0.9)) * (texture.height - 1);
  const left = Math.floor(sx),
    top = Math.floor(sy);
  const right = Math.min(left + 1, texture.width - 1),
    bottom = Math.min(top + 1, texture.height - 1);
  const value = (column: number, row: number) =>
    (cloudPixels[row * texture.width + column] ?? 0) / 255;
  const upper =
    value(left, top) * (1 - sx + left) + value(right, top) * (sx - left);
  const lower =
    value(left, bottom) * (1 - sx + left) + value(right, bottom) * (sx - left);
  return upper * (1 - sy + top) + lower * (sy - top);
}
export function atmosphereColour(
  scene: WeatherScene,
  light: number,
  x: number,
  y: number,
  width: number,
  appearance: "light" | "dark",
): Colour {
  const dark = appearance === "dark";
  if (scene.sky === "unknown") {
    return dark ? [28, 28, 30] : [246, 246, 248];
  }
  const ambient = weatherLight(scene.light, x, y, width, dark);
  const tone =
    scene.intensity === "heavy"
      ? light * 0.76
      : scene.intensity === "light"
        ? light * 0.85 + 0.12
        : light;
  let cloud = dark
    ? mix([10, 19, 27], [74, 85, 97], Math.pow(tone, 0.65))
    : mix([176, 191, 203], [238, 243, 247], tone);
  if (scene.light !== "constant") {
    cloud = mix(
      cloud,
      ambient,
      scene.light === "night" ? 0.24 : scene.light === "twilight" ? 0.32 : 0.12,
    );
  }
  if (scene.sky === "fog") {
    const bank = 0.73 + 0.09 * Math.sin((y / width) * 27 + light);
    return mix(cloud, dark ? [55, 61, 67] : [223, 228, 232], bank);
  }
  if (scene.sky === "overcast") {
    return cloud;
  }
  if (scene.sky === "clear") {
    return ambient;
  }
  // Fair skies have separate wisps; partly cloudy and shower skies have larger
  // broken cloud banks. The texture's contours make the gaps organic.
  const cover = scene.sky === "fair" ? 0.32 : scene.showers ? 0.8 : 0.66;
  const opacity = cover * (0.55 + 0.45 * smooth(light * 1.8));
  return mix(ambient, cloud, opacity);
}
