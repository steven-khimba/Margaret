import { defineConfig } from "@playwright/test";
const apiPort = process.env.MARGARET_E2E_API_PORT || "8799";
const webPort = process.env.MARGARET_E2E_WEB_PORT || "5190";
export default defineConfig({
  testDir: "./tests/e2e",
  outputDir: process.env.MARGARET_E2E_OUTPUT_DIR || "test-results",
  fullyParallel: false,
  workers: 1,
  use: {
    baseURL: "http://127.0.0.1:" + webPort,
    channel: "chrome",
    trace: "retain-on-failure",
  },
  webServer: [
    {
      command: "node --import tsx tests/e2e/server.ts",
      url: "http://127.0.0.1:" + apiPort + "/health",
      reuseExistingServer: false,
      timeout: 30000,
    },
    {
      command:
        "API_PROXY=http://127.0.0.1:" +
        apiPort +
        " npm run dev -w @margaret/web -- --port " +
        webPort,
      url: "http://127.0.0.1:" + webPort,
      reuseExistingServer: false,
    },
  ],
  reporter: "list",
});
