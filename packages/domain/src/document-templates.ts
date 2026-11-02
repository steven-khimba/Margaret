import { z } from "zod";

export const templateSpec = z
  .object({
    layout: z.enum(["classic", "letterhead", "compact"]),
    accent: z.enum(["ink", "forest", "blue"]),
    logoAssetId: z.string().min(1).max(200).nullable(),
    logoPosition: z.enum(["left", "center", "right"]),
    logoWidth: z.number().int().min(48).max(144),
    bankPosition: z.enum(["after_totals", "footer", "header_right"]),
    photoLayout: z.enum(["grid", "full_width"]),
    footer: z.string().trim().max(1000),
  })
  .strict();
export const templateChanges = templateSpec.partial().strict();
export const defaultTemplate = templateSpec.parse({
  layout: "classic",
  accent: "ink",
  logoAssetId: null,
  logoPosition: "left",
  logoWidth: 96,
  bankPosition: "after_totals",
  photoLayout: "grid",
  footer: "",
});
export const templateSnapshot = z
  .object({
    id: z.string(),
    version: z.number().int().nonnegative(),
    baseId: z.literal("margaret-standard-v1"),
    customized: z.boolean(),
    hash: z.string().length(64),
    spec: templateSpec,
  })
  .strict();
export const templatePreference = z
  .object({
    version: z.number().int().nonnegative(),
    confirmed: z.boolean(),
    template: templateSnapshot,
  })
  .strict();
