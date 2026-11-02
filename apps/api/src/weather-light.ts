import type { WeatherLight } from "../../../packages/domain/src/weather-symbols";
import { mixWeatherColour as mix, type Colour } from "./weather-colour";
import { smooth } from "./weather-scenes";

export function weatherLight(
  phase: WeatherLight,
  x: number,
  y: number,
  width: number,
  dark: boolean,
): Colour {
  if (phase === "constant") {
    return dark ? [10, 19, 27] : [200, 212, 222];
  }
  if (phase === "twilight") {
    // Polar twilight has ambient horizon light, with no sun or moon disk.
    const horizon = Math.exp(-Math.pow(y / width - 0.46, 2) * 14);
    return mix(
      dark ? [30, 34, 52] : [188, 202, 222],
      dark ? [70, 54, 57] : [231, 211, 202],
      horizon,
    );
  }
  const dx = (x - width * 0.88) / width,
    dy = (y - width * 0.1) / width;
  const distance = Math.hypot(dx, dy);
  const disc = 1 - smooth((distance - 0.038) / 0.009);
  const halo = Math.exp(-distance * distance * 60);
  if (phase === "night") {
    let sky = mix(
      dark ? [8, 17, 30] : [168, 189, 218],
      dark ? [33, 48, 69] : [216, 227, 242],
      halo,
    );
    const crescent = Math.hypot(dx - 0.025, dy - 0.009);
    sky = mix(
      sky,
      dark ? [73, 82, 94] : [245, 247, 251],
      disc * smooth((crescent - 0.034) / 0.005),
    );
    return sky;
  }
  const sky = mix(
    dark ? [14, 42, 64] : [180, 216, 239],
    dark ? [60, 73, 80] : [239, 238, 219],
    halo,
  );
  return mix(sky, dark ? [91, 82, 56] : [252, 245, 214], disc);
}
