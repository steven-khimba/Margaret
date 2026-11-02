import { readFile, writeFile } from "node:fs/promises";
import sharp from "sharp";
import { format } from "prettier";

// Build-time only. The Worker reads trusted pixel data, never SVG/HTML supplied by a client.
const names = [
  "clear-day",
  "clear-night",
  "partly-cloudy-day",
  "partly-cloudy-night",
  "partly-cloudy-day-rain",
  "partly-cloudy-night-rain",
  "rain",
  "overcast",
  "fog",
  "snow",
  "sleet",
  "thunderstorms-rain",
];
const assets: Record<string, string> = {};
for (const name of names) {
  const svg = await readFile(
    new URL(
      `../apps/ios/Sources/Assets.xcassets/meteocons-${name}.imageset/${name}.svg`,
      import.meta.url,
    ),
  );
  const pixels = await sharp(svg).resize(96, 96).ensureAlpha().raw().toBuffer();
  assets[name] = pixels.toString("base64");
}
await writeFile(
  new URL("../apps/api/assets/weather-pixels.json", import.meta.url),
  await format(JSON.stringify(assets), { parser: "json" }),
);
