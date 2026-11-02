export type Colour = readonly [number, number, number];
export function mixWeatherColour(
  first: Colour,
  second: Colour,
  amount: number,
): Colour {
  return [
    first[0] + (second[0] - first[0]) * amount,
    first[1] + (second[1] - first[1]) * amount,
    first[2] + (second[2] - first[2]) * amount,
  ];
}
export function blendWeatherPixel(
  pixels: Uint8Array,
  index: number,
  colour: Colour,
  alpha: number,
) {
  for (let channel = 0; channel < 3; channel++) {
    const original = pixels[index + channel] ?? 0;
    pixels[index + channel] = Math.round(
      original + ((colour[channel] ?? 0) - original) * alpha,
    );
  }
}
