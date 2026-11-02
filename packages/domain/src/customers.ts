import { z } from "zod";

export const CustomerInput = z
  .object({
    name: z.string().trim().min(1).max(160),
    email: z
      .string()
      .trim()
      .pipe(z.email().or(z.literal("")))
      .default(""),
    phone: z.string().trim().max(50).default(""),
    site: z.string().trim().max(500).default(""),
  })
  .strict();
export const CustomerUpdate = CustomerInput.extend({
  version: z.number().int().positive(),
}).strict();
export const customerRecord = z.object({
  id: z.string().min(1),
  name: z.string(),
  email: z.string(),
  phone: z.string(),
  site: z.string(),
  version: z.number().int().positive(),
});

/** Store a dialable international number, using the verified business country. */
export function customerPhone(value: string, country: "IE" | "GB") {
  if (value === "") {
    return "";
  }
  if (/[^+0-9 ().-]/.test(value)) {
    return undefined;
  }
  let number = value.replace(/[ ().-]/g, "");
  if (number.startsWith("00")) {
    number = "+" + number.slice(2);
  } else if (number.startsWith("0")) {
    number = (country === "IE" ? "+353" : "+44") + number.slice(1);
  }
  number = number.replace(/^\+(353|44)0/, "+$1");
  return /^\+[1-9][0-9]{6,14}$/.test(number) ? number : undefined;
}
