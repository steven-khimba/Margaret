import { defineConfig } from "vitest/config";
export default defineConfig({
  test: {
    include: ["tests/*.test.ts"],
    // Concurrent PGlite/WASM startups otherwise exhaust shared workstation resources.
    maxWorkers: 4,
  },
});
