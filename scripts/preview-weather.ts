import { serve } from "@hono/node-server";
import { createHash } from "node:crypto";
import { mkdir, writeFile } from "node:fs/promises";
import { Hono } from "hono";
import { weatherArtworkRequest } from "../packages/domain/src/weather-artwork";
import { weatherArtwork } from "../apps/api/src/weather-artwork";

// Isolated local artwork fixture server. No authentication, business data or provider calls.
const output = new URL(
  "../.taste-skill/weather-shared/responses/",
  import.meta.url,
);
await mkdir(output, { recursive: true });
const app = new Hono();
app.post("/weather", async (c) => {
  const body = await c.req.text();
  const input = weatherArtworkRequest.parse(JSON.parse(body));
  const result = await weatherArtwork(input);
  const name = createHash("sha256").update(body).digest("hex");
  await writeFile(new URL(name + ".json", output), JSON.stringify(result));
  await writeFile(new URL(name + ".request.json", output), body);
  return c.json(result);
});
serve({ fetch: app.fetch, hostname: "127.0.0.1", port: 18902 });
console.info("Weather artwork fixture server: http://127.0.0.1:18902/weather");
