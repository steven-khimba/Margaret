import { defineConfig } from "@playwright/test";
export default defineConfig({
  testDir: "./tests/e2e",
  fullyParallel: false,
  workers: 1,
  use: {
    baseURL: "http://127.0.0.1:5190",
    channel: "chrome",
    trace: "retain-on-failure",
  },
  webServer: [
    {
      command: "node --import tsx tests/e2e/server.ts",
      url: "http://127.0.0.1:8799/health",
      reuseExistingServer: false,
      timeout: 30000,
    },
    {
      command:
        "API_PROXY=http://127.0.0.1:8799 npm run dev -w @margaret/web -- --port 5190",
      url: "http://127.0.0.1:5190",
      reuseExistingServer: false,
    },
  ],
  reporter: "list",
});
