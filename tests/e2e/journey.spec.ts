import { required } from "../../packages/domain/src/required";
import { test, expect } from "@playwright/test";
import { z } from "zod";
let clientNumber = 10;
test.beforeEach(async ({ page, request, context }) => {
  // Each isolated browser represents a different client; keep production rate limits intact.
  await context.setExtraHTTPHeaders({
    "cf-connecting-ip": `192.0.2.${++clientNumber}`,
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
          "http://127.0.0.1:8799/test/code?email=browser@example.test",
        )
      ).json(),
    );
  await page.getByLabel("Sign-in code").fill(result.code);
  await page.getByRole("button", { name: "Sign in", exact: true }).click();
  await expect(
    page.getByRole("button", { name: "Sign out", exact: true }),
  ).toBeVisible();
  if (await page.getByLabel("Business name").isVisible()) {
    await page.getByLabel("Business name").fill("Test contractor");
    await page.getByRole("button", { name: "Create workspace" }).click();
  }
  await expect(
    page.getByRole("heading", { name: "Your working day" }),
  ).toBeVisible();
});
test("contractor creates, approves and customer accepts a quote", async ({
  page,
  context,
}) => {
  const pageErrors: string[] = [];
  page.on("pageerror", (error) => pageErrors.push(error.message));
  const title = "Hall repaint " + Date.now();
  await page.goto("/");
  await expect(
    page.getByRole("heading", { name: "Your working day" }),
  ).toBeVisible();
  if (process.env.UPDATE_MARKETING_SHOTS) {
    await page.screenshot({ path: "apps/site/public/screens/workspace.png" });
  }
  await page.getByRole("button", { name: "New enquiry" }).click();
  await page.getByLabel("Customer", { exact: true }).fill("Pilot customer");
  await page.getByLabel("Email", { exact: true }).fill("pilot@example.test");
  await page.getByLabel("Work requested").fill(title);
  await page.getByLabel("Site address").fill("Dublin");
  await page.getByRole("button", { name: "Save enquiry" }).click();
  await expect(
    page.getByRole("heading", { name: title, exact: true }),
  ).toBeVisible();
  await page.getByLabel("Site note").fill("Two coats, prepare walls first.");
  await page.getByRole("button", { name: "Save note" }).click();
  await expect(page.getByText("Two coats, prepare walls first.")).toBeVisible();
  if (process.env.UPDATE_MARKETING_SHOTS) {
    await page.screenshot({ path: "apps/site/public/screens/notebook.png" });
  }
  await page.getByRole("button", { name: "Prepare quote" }).click();
  await page.getByLabel("Work description").fill("Prepare and paint");
  await page.getByLabel("Quantity", { exact: true }).fill("0.5");
  await expect(
    page.getByRole("button", { name: "Send to approvals" }),
  ).toBeDisabled();
  await page.getByLabel("Quantity", { exact: true }).fill("1");
  await page.getByLabel("Unit price (EUR)").fill("500");
  await page.getByRole("button", { name: "Send to approvals" }).click();
  if (process.env.UPDATE_MARKETING_SHOTS) {
    await page.screenshot({ path: "apps/site/public/screens/approvals.png" });
  }
  const approval = page
    .locator(".approval")
    .filter({ has: page.getByRole("heading", { name: title, exact: true }) });
  await expect(approval).toContainText("€500.00");
  await approval.getByRole("button", { name: "Approve quote" }).click();
  const customerUrl = await page
    .getByRole("link", { name: "Open customer quote" })
    .getAttribute("href");
  expect(customerUrl).toBeTruthy();
  const customer = await context.newPage();
  await customer.goto(required(customerUrl));
  await expect(
    customer.getByRole("heading", { name: "€500.00" }),
  ).toBeVisible();
  await customer.getByLabel("Your full name").fill("Pilot customer");
  await customer.getByRole("button", { name: "Accept this quote" }).click();
  await expect(
    customer.getByText("This quote has been accepted."),
  ).toBeVisible();
  if (process.env.UPDATE_MARKETING_SHOTS) {
    await customer.screenshot({
      path: "apps/site/public/screens/customer.png",
    });
  }
  await customer.close();
  await page.getByRole("button", { name: "Close dialog" }).click();
  await page.getByRole("button", { name: "Jobs", exact: true }).click();
  await page.getByRole("button").filter({ hasText: title }).click();
  await expect(
    page.locator(".status").filter({ hasText: "accepted" }).first(),
  ).toBeVisible();
  await page.getByRole("button", { name: "Start work", exact: true }).click();
  await expect(page.locator(".status.in_progress")).toBeVisible();
  await expect(page.getByText("Two coats, prepare walls first.")).toBeVisible();
  await expect(page.getByText("€500.00", { exact: true })).toBeVisible();
  await page
    .getByRole("button", { name: "Mark work completed", exact: true })
    .click();
  await expect(page.locator(".status.completed")).toBeVisible();
  await expect(page.getByLabel("Site note")).toBeVisible();
  await expect(page.getByText("€500.00", { exact: true })).toBeVisible();
  expect(pageErrors).toEqual([]);
});
test("phone navigation and memory confirmation", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto("/");
  await page.getByRole("button", { name: "Toggle navigation" }).click();
  await page.getByRole("button", { name: "Memory", exact: true }).click();
  const memory = "Keep Friday afternoons clear " + Date.now();
  await page.getByLabel("Remember this").fill(memory);
  await page.getByRole("button", { name: "Confirm and remember" }).click();
  await expect(page.getByText(memory)).toBeVisible();
  await page
    .locator(".memory")
    .filter({ hasText: memory })
    .getByRole("button", { name: "Forget" })
    .click();
  await expect(page.getByText(memory)).toHaveCount(0);
  await page.screenshot({
    path: ".taste-skill/app/mobile-memory.png",
    fullPage: true,
  });
});

test("phone dock opens every workspace area and keeps dark-mode forms usable", async ({
  page,
}) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.emulateMedia({ colorScheme: "dark", reducedMotion: "reduce" });
  await page.goto("/");
  const navigation = page.getByRole("navigation", { name: "Main navigation" });
  for (const name of ["Jobs", "Approvals", "Memory", "Settings", "Today"]) {
    const destination = navigation.getByRole("button", { name, exact: true });
    await destination.click();
    await expect(destination).toHaveAttribute("aria-current", "page");
    await expect(
      page.getByRole("heading", {
        name: name === "Today" ? "Your working day" : name,
        exact: true,
      }),
    ).toBeVisible();
  }
  await page.getByRole("button", { name: "New enquiry", exact: true }).click();
  const dialog = page.getByRole("dialog");
  await expect(dialog).toBeVisible();
  await page
    .getByLabel("Customer", { exact: true })
    .fill("Mobile pilot customer");
  await page.getByLabel("Work requested").fill("Phone enquiry " + Date.now());
  await dialog.getByRole("button", { name: "Save enquiry" }).click();
  await expect(dialog).toHaveCount(0);
  await page
    .getByLabel("Site note")
    .fill("Measure the hall on the site visit.");
  await page.getByRole("button", { name: "Save note", exact: true }).click();
  await expect(
    page.getByText("Measure the hall on the site visit."),
  ).toBeVisible();
  await page.setViewportSize({ width: 320, height: 740 });
  expect(
    await page.evaluate(
      () => document.documentElement.scrollWidth <= window.innerWidth,
    ),
  ).toBe(true);
  const jobs = navigation.getByRole("button", { name: "Jobs", exact: true });
  await jobs.focus();
  await page.keyboard.press("Enter");
  await expect(
    page.getByRole("heading", { name: "Jobs", exact: true }),
  ).toBeVisible();
});

test("sign-out removes workspace access and survives reload", async ({
  page,
}) => {
  await page.getByRole("button", { name: "Sign out", exact: true }).click();
  await expect(
    page.getByRole("button", { name: "Continue with Apple" }),
  ).toBeVisible();
  await page.reload();
  await expect(
    page.getByRole("button", { name: "Email me a code" }),
  ).toBeVisible();
  await expect(
    page.getByRole("button", { name: "New enquiry", exact: true }),
  ).toHaveCount(0);
});
