import {
  expect,
  type Page,
  type APIRequestContext,
  type BrowserContext,
  type TestInfo,
} from "@playwright/test";
import { z } from "zod";
let clientNumber = 10;
export async function signInBrowser(
  {
    page,
    request,
    context,
  }: { page: Page; request: APIRequestContext; context: BrowserContext },
  testInfo: TestInfo,
) {
  // Each isolated browser represents a different client; keep production rate limits intact.
  await context.setExtraHTTPHeaders({
    "cf-connecting-ip": `192.0.${testInfo.workerIndex + 2}.${++clientNumber}`,
  });
  await page.goto("/");
  await expect(
    page.getByRole("button", { name: "Continue with Apple" }),
  ).toBeVisible();
  await expect(
    page.getByRole("button", { name: "Continue with Google" }),
  ).toBeVisible();
  await expect(
    page.getByRole("button", { name: "Continue with Microsoft" }),
  ).toBeVisible();
  await page.getByLabel("Email", { exact: true }).fill("browser@example.test");
  await page.getByRole("button", { name: "Email me a code" }).click();
  await expect(page.getByLabel("Sign-in code")).toBeVisible();
  const result = z
    .object({ code: z.string() })
    .parse(
      await (
        await request.get(
          "http://127.0.0.1:" +
            (process.env.MARGARET_E2E_API_PORT || "8799") +
            "/test/code?email=browser@example.test",
        )
      ).json(),
    );
  await page.getByLabel("Sign-in code").fill(result.code);
  await page.getByRole("button", { name: "Sign in", exact: true }).click();
  await expect(
    page.getByRole("button", { name: "Sign out", exact: true }),
  ).toBeVisible();
  await expect(
    page
      .getByRole("heading", { name: "Your working day" })
      .or(page.getByRole("heading", { name: "Your business", exact: true })),
  ).toBeVisible();
  if (await page.getByLabel("Business name").isVisible()) {
    await page.getByLabel("Business name").fill("Test contractor");
    await page.getByRole("button", { name: "Create workspace" }).click();
  }
  await expect(
    page.getByRole("heading", { name: "Your working day" }),
  ).toBeVisible();
}
