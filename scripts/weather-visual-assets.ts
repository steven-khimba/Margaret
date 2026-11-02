import { readFile, writeFile } from "node:fs/promises";
import { createHash } from "node:crypto";
import { z } from "zod";
import { format } from "prettier";
import { weatherArtwork } from "../apps/api/src/weather-artwork";
import { weatherArtworkRequest } from "../packages/domain/src/weather-artwork";

// Recorded synthetic requests make the offline native fixtures reproducible after
// renderer changes, including older device sizes that are still in the bundle.
const root = new URL("../apps/ios/Tests/Fixtures/", import.meta.url);
const raw: unknown = JSON.parse(
  await readFile(new URL("weather-artwork-requests.json", root), "utf8"),
);
const requests = z
  .record(z.string().regex(/^[a-f0-9]{64}$/), weatherArtworkRequest)
  .parse(raw);
const catalog = new Map<string, { name: string; height: number }>();
function ordered(value: unknown): unknown {
  if (Array.isArray(value)) {
    return value.map((item: unknown) => ordered(item));
  }
  if (value !== null && typeof value === "object") {
    return Object.fromEntries(
      Object.entries(value)
        .sort(([a], [b]) => a.localeCompare(b))
        .map(([key, item]: [string, unknown]) => [key, ordered(item)]),
    );
  }
  return value;
}
for (const [name, request] of Object.entries(requests)) {
  const digest = createHash("sha256")
    .update(JSON.stringify(ordered(request)))
    .digest("hex");
  if (digest !== name) {
    throw new Error("Weather fixture request does not match its content hash");
  }
  const signature = createHash("sha256")
    .update(
      JSON.stringify(
        ordered({
          appearance: request.appearance,
          startsAt: request.startsAt,
          endsAt: request.endsAt,
          periods: request.periods,
        }),
      ),
    )
    .digest("hex");
  const previous = catalog.get(signature);
  // Keep a regular-height reference for layout tests at unrecorded device sizes.
  if (
    !previous ||
    Math.abs(request.height - 320) < Math.abs(previous.height - 320)
  ) {
    catalog.set(signature, { name, height: request.height });
  }
  await writeFile(
    new URL(`WeatherArtwork/${name}.json`, root),
    await format(JSON.stringify(await weatherArtwork(request)), {
      parser: "json",
    }),
  );
}
await writeFile(
  new URL("weather-artwork-catalog.json", root),
  await format(
    JSON.stringify(
      Object.fromEntries(
        [...catalog]
          .sort(([a], [b]) => a.localeCompare(b))
          .map(([key, value]) => [key, value.name]),
      ),
    ),
    { parser: "json" },
  ),
);
console.info(
  `Generated ${Object.keys(requests).length} synthetic weather artwork fixtures.`,
);
