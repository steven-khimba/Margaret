import { chromium, expect } from "@playwright/test";
import { mkdir } from "node:fs/promises";
const origin = process.env.MARGARET_SITE_URL || "https://margaret.khimba.ai";
const url = new URL(origin);
const address = process.env.MARGARET_SITE_RESOLVER;
const browser = await chromium.launch({
  channel: "chrome",
  headless: true,
  args: address ? [`--host-resolver-rules=MAP ${url.hostname} ${address}`] : [],
});
try {
  const page = await browser.newPage({
      viewport: { width: 1440, height: 1000 },
    }),
    errors: string[] = [];
  page.on("pageerror", (error) => errors.push(error.message));
  const response = await page.goto(origin, { waitUntil: "networkidle" });
  expect(response?.status()).toBe(200);
  expect(response?.headers()["content-security-policy"]).toContain(
    "script-src 'self'",
  );
  await expect(page.getByRole("heading", { level: 1 })).toContainText(
    "More time for the work",
  );
  await page.getByLabel("Days", { exact: true }).fill("3");
  await page.getByLabel("Daily price (€)", { exact: true }).fill("150");
  await page.getByRole("button", { name: "Update quote", exact: true }).click();
  await expect(page.locator("#total")).toHaveText("€450.00");
  await expect(page.locator(".how article").first()).toHaveCSS("opacity", "1");
  for (const image of await page.locator("img").all()) {
    await image.scrollIntoViewIfNeeded();
    await expect
      .poll(() =>
        image.evaluate((element) => (element as HTMLImageElement).naturalWidth),
      )
      .toBeGreaterThan(0);
  }
  await page.evaluate(() => window.scrollTo(0, 0));
  await mkdir(".taste-skill/site/live", { recursive: true });
  await page.screenshot({
    path: ".taste-skill/site/live/desktop.png",
    fullPage: true,
  });
  await page.setViewportSize({ width: 390, height: 844 });
  await page.screenshot({
    path: ".taste-skill/site/live/mobile.png",
    fullPage: true,
  });
  await page.getByRole("link", { name: /^Pilot status/ }).click();
  await expect(page.getByRole("heading", { level: 1 })).toContainText(
    "is getting ready",
  );
  const api = await page.evaluate(async () => {
    const r = await fetch("/api/bootstrap");
    return { status: r.status, body: await r.text() };
  });
  expect(api.status).toBe(503);
  expect(api.body).not.toContain("local-owner");
  expect(errors).toEqual([]);
  console.log(
    JSON.stringify({
      origin,
      https: true,
      render: true,
      calculator: true,
      pilotStatus: true,
      privateApiDenied: true,
      pageErrors: errors.length,
      ...(address ? { resolverOverride: address } : {}),
    }),
  );
} finally {
  await browser.close();
}
