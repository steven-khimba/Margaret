import sharp from "sharp";
const groups = {
  details:["weather-expanded-customer-dark-regular","weather-expanded-customer-light-regular","weather-rain-dark-regular","weather-rain-light-regular"],
  accessibility:["weather-expanded-customer-dark-accessibility","weather-expanded-customer-light-accessibility","weather-expanded-customer-dark-accessibility-lower","weather-expanded-customer-light-accessibility-lower"],
  timeline:["weather-changing-dark-regular","weather-changing-light-regular","weather-brief-rain-dark-accessibility-lower","weather-partial-light-accessibility-lower"],
  list:["job-list-weather-icon-dark-regular","job-list-weather-icon-light-regular","job-list-weather-icon-dark-accessibility","job-list-weather-icon-light-accessibility"],
  sheets:["planned-time-sheet-dark-regular","planned-time-sheet-light-regular","schedule-schedule-error-dark-accessibility-lower","schedule-read-only-light-accessibility-lower"]
};
for (const [name, files] of Object.entries(groups)) {
  const composites = [];
  for (const [i,file] of files.entries()) {
    composites.push({input:await sharp(new URL(((file.startsWith("weather-brief-rain") || file.startsWith("weather-partial")) && file.endsWith("accessibility-lower") ? "offline-ui/" : "native/")+file+".png",import.meta.url).pathname).resize(440,956).png().toBuffer(),left:(i%2)*440,top:Math.floor(i/2)*980+24});
    const label=Buffer.from('<svg width="440" height="24"><rect width="440" height="24" fill="#ddd"/><text x="6" y="16" font-family="sans-serif" font-size="11">'+file+'</text></svg>');
    composites.push({input:label,left:(i%2)*440,top:Math.floor(i/2)*980});
  }
  await sharp({create:{width:880,height:1960,channels:3,background:"#ddd"}}).composite(composites).png().toFile(new URL(name+"-review.png",import.meta.url).pathname);
}
