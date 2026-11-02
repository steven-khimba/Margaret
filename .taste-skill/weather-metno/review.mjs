import sharp from 'sharp';
const groups={
 'precipitation':['weather-lightrain-dark-regular','weather-heavyrain-dark-regular','weather-sleetandthunder-light-regular','weather-heavysnowandthunder-light-regular'],
 'skies':['weather-fair_day-light-regular','weather-partlycloudy_polartwilight-dark-regular','weather-rainshowers_night-dark-regular','weather-fog-light-regular'],
 'accessibility':['weather-lightssleetshowersandthunder_polartwilight-dark-accessibility','weather-heavysnowshowers_day-light-accessibility','weather-lightssleetshowersandthunder_polartwilight-dark-accessibility-lower','weather-heavysnowshowers_day-light-accessibility-lower'],
 'timeline':['weather-changing-dark-regular','weather-brief-rain-light-regular','weather-partial-dark-regular','weather-unavailable-light-regular'],
 'forms':['planned-time-sheet-dark-regular','planned-time-sheet-light-regular','schedule-schedule-error-dark-accessibility-lower','schedule-read-only-light-accessibility-lower'],
 'lists':['job-list-weather-icon-dark-regular','job-list-weather-icon-light-regular','job-list-weather-icon-dark-accessibility','job-list-weather-icon-light-accessibility']
};
for (const [name,files] of Object.entries(groups)) {
 const composites=[];
 for(const [i,file]of files.entries()) {
   composites.push({input:await sharp(new URL((['skies','precipitation','accessibility'].includes(name)?'offline/':'native/')+file+'.png',import.meta.url).pathname).resize(440,956).png().toBuffer(),left:(i%2)*440,top:Math.floor(i/2)*980+24});
   const label=Buffer.from(`<svg width="440" height="24"><rect width="440" height="24" fill="#ddd"/><text x="6" y="16" font-family="sans-serif" font-size="10">${file}</text></svg>`);
   composites.push({input:label,left:(i%2)*440,top:Math.floor(i/2)*980});
 }
 await sharp({create:{width:880,height:1960,channels:3,background:'#ddd'}}).composite(composites).png().toFile(new URL(name+'-review.png',import.meta.url).pathname);
}
