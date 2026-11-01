import { readFile } from "node:fs/promises";
import { parseConfigFileTextToJson } from "typescript";
import { z } from "zod";
import { expect, it } from "vitest";

it("disables automatic URL logging while retaining application diagnostics", async () => {
  const path = new URL("../apps/api/wrangler.jsonc", import.meta.url);
  const parsed = parseConfigFileTextToJson(
    path.pathname,
    await readFile(path, "utf8"),
  );
  expect(parsed.error).toBeUndefined();
  const config = z
    .object({
      observability: z.object({
        enabled: z.boolean(),
        logs: z.object({ enabled: z.boolean(), invocation_logs: z.boolean() }),
        traces: z.object({ enabled: z.boolean() }),
      }),
    })
    .parse(parsed.config);
  expect(config.observability.enabled).toBe(true);
  expect(config.observability.logs.invocation_logs).toBe(false);
  expect(config.observability.logs.enabled).toBe(true);
  expect(config.observability.traces.enabled).toBe(false);
});
