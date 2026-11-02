import { defineConfig } from "vitest/config";
export default defineConfig({
  test: {
    include: ["tests/*.test.ts"],
    // Each file can start WASM Postgres. Keep CI startup contention below the
    // unchanged test deadlines; concurrency within each test remains exercised.
    maxWorkers: process.env.CI === "true" ? 1 : 4,
  },
});
