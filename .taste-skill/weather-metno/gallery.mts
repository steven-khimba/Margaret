import { mkdir, writeFile } from 'node:fs/promises';
import sharp from 'sharp';
import { weatherArtwork } from '../../apps/api/src/weather-artwork.ts';
import { metWeatherSymbols } from '../../packages/domain/src/weather-symbols.ts';
const root = '.taste-skill/weather-metno';
await mkdir(root + '/scenes', {recursive:true});
for (const appearance of ['light','dark'] as const) {
  const tiles = [];
  for (const [index, meta] of metWeatherSymbols.entries()) {
    const request = { width: 320, height: 200, appearance, startsAt:'2026-11-02T10:00:00Z', endsAt:'2026-11-02T18:00:00Z', periods:[{symbol:meta.code, periodStart:'2026-11-02T10:00:00Z',periodEnd:'2026-11-02T18:00:00Z'}] };
    const response = await weatherArtwork(request);
    const png = Buffer.from(response.data, 'base64');
    await writeFile(`${root}/scenes/${meta.code}-${appearance}.png`, png);
    const dark=appearance==='dark';
    const label = Buffer.from(`<svg width="320" height="244"><rect y="200" width="320" height="44" fill="${dark?'#111':'#fff'}"/><text x="10" y="220" fill="${dark?'#ddd':'#111'}" font-family="Arial" font-size="12">${meta.label}</text><text x="10" y="236" fill="${dark?'#aaa':'#555'}" font-family="Arial" font-size="11">${meta.light}</text></svg>`);
    const tile = await sharp({create:{width:320,height:244,channels:4,background:dark?'#111':'#fff'}}).composite([{input:png,left:0,top:0},{input:label,left:0,top:0}]).png().toBuffer();
    tiles.push({input:tile,left:(index%6)*320,top:Math.floor(index/6)*244});
  }
  await sharp({create:{width:1920,height:Math.ceil(tiles.length/6)*244,channels:4,background:appearance==='dark'?'#111':'#fff'}}).composite(tiles).png().toFile(`${root}/all-symbols-${appearance}.png`);
}
