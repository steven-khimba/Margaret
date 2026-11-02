import { writeFile } from "node:fs/promises";
import { weatherArtwork } from "../../apps/api/src/weather-artwork.ts";
const base = { width:480, height:320, startsAt:"2026-11-02T10:00:00Z", endsAt:"2026-11-02T18:00:00Z" };
for (const appearance of ["light","dark"] as const) {
  for (const symbol of ["rain","cloudy","clearsky_day","clearsky_night","snow"]) {
    const response = await weatherArtwork({...base, appearance, periods:[{periodStart:base.startsAt,periodEnd:base.endsAt,symbol}]});
    await writeFile(new URL(symbol+"-"+appearance+".png",import.meta.url),Buffer.from(response.data,"base64"));
    console.log(symbol,appearance,response.data.length);
  }
}
