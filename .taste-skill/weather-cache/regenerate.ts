import { readFile, readdir, writeFile } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { weatherArtwork } from '../../apps/api/src/weather-artwork';
import { weatherArtworkRequest } from '../../packages/domain/src/weather-artwork';
const directory = 'apps/ios/Tests/Fixtures/WeatherArtwork';
const files = (await readdir(directory)).filter((name) => name.endsWith('.json'));
const names = new Set(files.map((name) => name.slice(0, -5)));
const dimensions = new Map<string, { width: number; height: number }>();
for (const file of files) {
  const result = JSON.parse(await readFile(directory + '/' + file, 'utf8'));
  dimensions.set(result.width + ':' + result.height, { width: result.width, height: result.height });
}
const iso = (date: number) => new Date(date).toISOString().replace('.000Z', 'Z');
const start = (1793613600 + 5400) * 1000;
const fields = ['width', 'height', 'appearance', 'startsAt', 'endsAt', 'periods', 'periodStart', 'periodEnd', 'symbol', 'precipitationMm', 'precipitationChance', 'hasPrecipitationChance'].sort();
const matched = new Set<string>();
const inputs: Record<string, unknown> = {};
for (const appearance of ['light', 'dark']) {
 for (const state of ['sun', 'rain', 'changing', 'brief rain', 'partial', 'night', 'unknown probability']) {
  const long = state !== 'unknown probability';
  const periods = [];
  let cursor = start;
  for (let index = 0; index < (long ? 9 : 1); index++) {
   const hour = (cursor - start) / 3600000;
   if (state === 'partial' && hour > 3) break;
   const rain = state === 'rain' || (state === 'changing' && hour >= 3 && hour < 6) || (state === 'brief rain' && hour >= 4 && hour < 5) || (state === 'partial' && hour >= 2);
   const periodStart = Math.floor(cursor / 3600000) * 3600000;
   periods.push({ periodStart: iso(periodStart), periodEnd: iso(periodStart + 3600000), symbol: rain ? 'rain' : state === 'night' ? 'clearsky_night' : 'clearsky_day', precipitationMm: rain ? 1.5 : 0, ...(rain ? { precipitationChance: state === 'brief rain' ? 1 : 70 } : {}) });
   cursor = periodStart + 3600000;
  }
  for (const size of dimensions.values()) {
   const query = { ...size, appearance, startsAt: iso(start), endsAt: long ? iso(start + 8 * 3600000) : periods[0]?.periodEnd, periods };
   const json = JSON.stringify(query, fields);
   const hash = createHash('sha256').update(json).digest('hex');
   if (!names.has(hash)) continue;
   matched.add(hash);
   inputs[hash] = query;
   if (process.argv.includes('--write')) await writeFile(directory + '/' + hash + '.json', JSON.stringify(await weatherArtwork(weatherArtworkRequest.parse(query))) + '\n');
  }
 }
}
console.log({ total: files.length, matched: matched.size, unmatched: [...names].filter((name) => !matched.has(name)) });
if (matched.size !== files.length) throw new Error('Fixture query mismatch');
await writeFile('.taste-skill/weather-cache/fixture-inputs.json', JSON.stringify(inputs, null, 2));
