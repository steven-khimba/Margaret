import { writeFile } from "node:fs/promises";
import { format } from "prettier";
import sharp from "sharp";

// Build-time preparation only. The Worker samples trusted luminance pixels without
// decoding images, loading native libraries or contacting an image service.
const width = 480;
const height = 320;
const pixels = await sharp(
  new URL("../apps/api/assets/weather/atmospheric-clouds.png", import.meta.url)
    .pathname,
)
  .resize(width, height)
  .removeAlpha()
  .greyscale()
  .raw()
  .toBuffer();
await writeFile(
  new URL("../apps/api/assets/weather-atmosphere.json", import.meta.url),
  await format(
    JSON.stringify({ width, height, pixels: pixels.toString("base64") }),
    {
      parser: "json",
    },
  ),
);
