// MET Norway Locationforecast 2.0 symbol vocabulary, checked 2026-11-02.
// https://github.com/metno/weathericons/blob/89e3173756248b4696b9b10677b66c4ef435db53/weather/README.md
export type WeatherCloud =
  "clear" | "fair" | "partlyCloudy" | "overcast" | "fog";
export type WeatherPrecipitation = "none" | "rain" | "sleet" | "snow";
export type WeatherIntensity = "none" | "light" | "moderate" | "heavy";
export type WeatherLight = "constant" | "day" | "night" | "twilight";
export type WeatherSymbol = Readonly<{
  code: string;
  label: string;
  cloud: WeatherCloud;
  precipitation: WeatherPrecipitation;
  intensity: WeatherIntensity;
  light: WeatherLight;
  showers: boolean;
  thunder: boolean;
}>;
type Definition = Omit<WeatherSymbol, "code" | "light"> & { variants: boolean };

function vocabulary(): readonly WeatherSymbol[] {
  const conditions = new Map<string, Definition>();
  for (const [code, label, cloud, variants] of [
    ["clearsky", "Clear sky", "clear", true],
    ["fair", "Fair", "fair", true],
    ["partlycloudy", "Partly cloudy", "partlyCloudy", true],
    ["cloudy", "Cloudy", "overcast", false],
    ["fog", "Fog", "fog", false],
  ] as const) {
    conditions.set(code, {
      label,
      cloud,
      variants,
      precipitation: "none",
      intensity: "none",
      showers: false,
      thunder: false,
    });
  }
  for (const precipitation of ["rain", "sleet", "snow"] as const) {
    for (const intensity of ["light", "moderate", "heavy"] as const) {
      for (const showers of [false, true]) {
        for (const thunder of [false, true]) {
          const prefix = intensity === "moderate" ? "" : intensity;
          // These two misspellings are part of MET's published API contract.
          const legacy =
            intensity === "light" &&
            showers &&
            thunder &&
            precipitation !== "rain"
              ? "s"
              : "";
          const code =
            prefix +
            legacy +
            precipitation +
            (showers ? "showers" : "") +
            (thunder ? "andthunder" : "");
          const words =
            (prefix ? prefix + " " : "") +
            precipitation +
            (showers ? " showers" : "") +
            (thunder ? " and thunder" : "");
          conditions.set(code, {
            label: words.charAt(0).toUpperCase() + words.slice(1),
            cloud: showers ? "partlyCloudy" : "overcast",
            precipitation,
            intensity,
            showers,
            thunder,
            variants: showers,
          });
        }
      }
    }
  }
  return [...conditions].flatMap<WeatherSymbol>(
    ([code, { variants, ...condition }]) =>
      variants
        ? (["day", "night", "twilight"] as const).map((light) => ({
            ...condition,
            code: code + "_" + (light === "twilight" ? "polartwilight" : light),
            light,
          }))
        : [{ ...condition, code, light: "constant" as const }],
  );
}
export const metWeatherSymbols = vocabulary();
const byCode = new Map(
  metWeatherSymbols.map((symbol) => [symbol.code, symbol]),
);
export function weatherSymbol(code: string): WeatherSymbol | null {
  // Exact matching keeps future/unrecognised symbols unknown, rather than inferring
  // a weather condition from a substring or inventing unsupported suffix variants.
  return byCode.get(code) ?? null;
}
