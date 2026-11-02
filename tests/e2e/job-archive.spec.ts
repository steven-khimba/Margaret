import { expect, test } from "@playwright/test";
import { mkdir, writeFile } from "node:fs/promises";
import { jobRecord } from "../../packages/domain/src/contracts";
import { jobArchiveInput } from "../../packages/domain/src/job-archive";
import { signInBrowser } from "./browser-session";

test.beforeEach(signInBrowser);
test("archive retries keep one operation and a restored job keeps its notes", async ({
  page,
}) => {
  const headers = {
    Origin: new URL(page.url()).origin,
    "X-Business-Id": await page.evaluate(
      () => localStorage.getItem("margaret.business") || "",
    ),
    "Idempotency-Key": crypto.randomUUID(),
  };
  const job = jobRecord.parse(
    await (
      await page.request.post("/api/jobs", {
        headers,
        data: {
          customer: "Niamh Byrne",
          title: "Patio repair archive journey",
          site: "Dublin",
        },
      })
    ).json(),
  );
  await page.request.post(`/api/jobs/${job.id}/notes`, {
    headers,
    data: {
      customerId: job.customer_id,
      contextVersion: job.context_version,
      text: "Keep the narrow gate clear.",
    },
  });
  await page.goto("/");
  await page.getByRole("button", { name: "Jobs", exact: true }).click();
  await page.getByRole("button").filter({ hasText: job.title }).click();
  await page.getByRole("button", { name: "Archive job", exact: true }).click();
  await page.getByRole("button", { name: "Cancel", exact: true }).click();
  await expect(
    page.getByText("Keep the narrow gate clear.", { exact: true }),
  ).toBeVisible();
  const operations: string[] = [];
  await page.route(`**/api/jobs/${job.id}/archive`, async (route) => {
    const raw: unknown = JSON.parse(route.request().postData() || "null");
    operations.push(jobArchiveInput.parse(raw).operation);
    const response = await route.fetch();
    if (operations.length === 1) {
      await route.fulfill({
        status: 503,
        json: { error: "Test reply interrupted after commit" },
      });
    } else {
      await route.fulfill({ response });
    }
  });
  await page.getByRole("button", { name: "Archive job", exact: true }).click();
  await page.getByRole("button", { name: "Archive job", exact: true }).click();
  await expect(page.getByRole("alert")).toContainText("Retry safely");
  await page.getByRole("button", { name: "Archive job", exact: true }).click();
  await expect(page.getByRole("status")).toContainText("Job archived");
  expect(operations).toHaveLength(2);
  expect(operations[0]).toBe(operations[1]);
  await expect(
    page.getByRole("button").filter({ hasText: job.title }),
  ).toHaveCount(0);
  await page
    .getByRole("button", { name: "Archived jobs", exact: true })
    .click();
  await expect(
    page.getByRole("button").filter({ hasText: job.title }),
  ).toBeVisible();
  await mkdir(".taste-skill/job-archive", { recursive: true });
  await page.emulateMedia({ reducedMotion: "reduce" });
  await writeFile(
    ".taste-skill/job-archive/review.html",
    (await page.content()).replace(/<script\b[\s\S]*?<\/script>/g, ""),
  );
  for (const width of [1440, 768, 390]) {
    await page.setViewportSize({ width, height: 900 });
    await page.screenshot({
      path: `.taste-skill/job-archive/web-list-${width}.png`,
      fullPage: true,
    });
  }
  await page.emulateMedia({ colorScheme: "dark", reducedMotion: "reduce" });
  await page.screenshot({
    path: ".taste-skill/job-archive/web-list-dark.png",
    fullPage: true,
  });
  await page.getByRole("button").filter({ hasText: job.title }).click();
  await expect(
    page.getByText("Keep the narrow gate clear.", { exact: true }),
  ).toBeVisible();
  await expect(
    page.getByRole("button", { name: "Save note", exact: true }),
  ).toHaveCount(0);
  await page.getByRole("button", { name: "Restore job", exact: true }).click();
  await page.evaluate(() => window.scrollTo(0, 0));
  await page.screenshot({
    path: ".taste-skill/job-archive/web-restore-confirmation.png",
    fullPage: true,
  });
  await page.getByRole("button", { name: "Restore job", exact: true }).click();
  await expect(page.getByRole("status")).toContainText("Job restored");
  await expect(
    page.getByRole("button").filter({ hasText: job.title }),
  ).toBeVisible();
  await page.getByRole("button").filter({ hasText: job.title }).click();
  await expect(
    page.getByText("Keep the narrow gate clear.", { exact: true }),
  ).toBeVisible();
  await expect(
    page.getByRole("button", { name: "Save note", exact: true }),
  ).toBeVisible();
});
