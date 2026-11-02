import { readFile, writeFile } from "node:fs/promises";
import { format } from "prettier";
import { metWeatherSymbols } from "../packages/domain/src/weather-symbols";

const path = "apps/ios/Sources/WeatherSymbols.json";
const source = await format(JSON.stringify(metWeatherSymbols), {
  parser: "json",
});
if (process.argv.includes("--check")) {
  if ((await readFile(path, "utf8")) !== source) {
    throw new Error("Native weather vocabulary is out of date");
  }
} else {
  await writeFile(path, source);
}
