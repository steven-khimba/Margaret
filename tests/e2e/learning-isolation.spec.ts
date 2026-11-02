import { test, expect } from "@playwright/test";
import { z } from "zod";
import { signInBrowser } from "./browser-session";
import { mkdir, writeFile } from "node:fs/promises";
test.beforeEach(signInBrowser);
test("job selections keep their original customer binding until explicitly reopened", async ({
  page,
}) => {
  const headers = {
    Origin: new URL(page.url()).origin,
    "X-Business-Id":
      (await page.evaluate(() => localStorage.getItem("margaret.business"))) ||
      "",
  };
  const shape = z.object({ id: z.string(), customer_id: z.string() });
  const create = async (customer: string) =>
    shape.parse(
      await (
        await page.request.post("/api/jobs", {
          headers: { ...headers, "Idempotency-Key": crypto.randomUUID() },
          data: { customer, title: "Binding fixture " + customer },
        })
      ).json(),
    );
  const a = await create("Original selection"),
    b = await create("Replacement selection");
  await page.reload();
  await page.getByRole("button", { name: "Memory", exact: true }).click();
  await page.getByLabel("Working with").selectOption("job:" + a.id);
  await page
    .getByLabel("Your message")
    .fill("Original customer private message");
  const relink = await page.request.post(`/api/jobs/${a.id}/customer`, {
    headers,
    data: { customerId: b.customer_id, version: 1 },
  });
  expect(relink.status()).toBe(200);
  const attempts: { customerId: string; contextVersion: number }[] = [];
  await page.route("**/api/assistant", async (route) => {
    const body = z
      .object({
        context: z.object({
          customerId: z.string(),
          contextVersion: z.number(),
        }),
      })
      .parse(route.request().postDataJSON());
    attempts.push(body.context);
    await route.fulfill({
      status: 409,
      json: {
        error:
          "This job's customer context changed. Reopen the job before continuing.",
      },
    });
  });
  await page.getByRole("button", { name: "Ask Margaret", exact: true }).click();
  await expect(page.getByRole("alert").last()).toContainText(
    "customer context changed",
  );
  expect(attempts).toEqual([{ customerId: a.customer_id, contextVersion: 1 }]);
  await expect(
    page.getByRole("heading", { name: /Talk it through/ }),
  ).toContainText("Original selection");
  await page.reload();
  await page.getByRole("button", { name: "Memory", exact: true }).click();
  await page.getByLabel("Working with").selectOption("job:" + a.id);
  await page.getByLabel("Your message").fill("New customer message");
  await page.getByRole("button", { name: "Ask Margaret", exact: true }).click();
  await expect.poll(() => attempts.length).toBe(2);
  expect(attempts[1]).toEqual({ customerId: b.customer_id, contextVersion: 2 });
});

test("historical conversations remain readable and deletable in their original customer's history", async ({
  page,
}) => {
  const headers = {
    Origin: new URL(page.url()).origin,
    "X-Business-Id":
      (await page.evaluate(() => localStorage.getItem("margaret.business"))) ||
      "",
  };
  const title = "Historical fixture " + crypto.randomUUID();
  expect(
    (
      await page.request.post("/api/jobs", {
        headers: { ...headers, "Idempotency-Key": crypto.randomUUID() },
        data: { customer: "Historical original", title },
      })
    ).status(),
  ).toBe(201);
  const archived = z
    .object({ originalCustomerId: z.string(), conversationId: z.string() })
    .parse(
      await (
        await page.request.post(
          "http://127.0.0.1:" +
            (process.env.MARGARET_E2E_API_PORT || "8799") +
            "/test/relink-job",
          { data: { title } },
        )
      ).json(),
    );
  await page.reload();
  await page.getByRole("button", { name: "Memory", exact: true }).click();
  await page
    .getByLabel("Working with")
    .selectOption("customer:" + archived.originalCustomerId);
  await page
    .getByRole("combobox", { name: "Conversation", exact: true })
    .selectOption(archived.conversationId);
  await expect(
    page.getByText("Original customer site discussion", { exact: true }),
  ).toBeVisible();
  await expect(
    page.getByText(
      "Historical conversation · read-only. Start a new conversation to continue.",
    ),
  ).toBeVisible();
  await page
    .getByLabel("Your message")
    .fill("Do not continue this conversation");
  await expect(
    page.getByRole("button", { name: "Ask Margaret", exact: true }),
  ).toBeDisabled();
  const rendered = await page.evaluate(() => {
    const copy = document.documentElement.cloneNode(true);
    if (!(copy instanceof HTMLElement)) {
      throw new Error("Missing rendered document");
    }
    copy
      .querySelectorAll("script,link[rel=stylesheet],link[rel=modulepreload]")
      .forEach((element) => element.remove());
    return "<!doctype html>" + copy.outerHTML;
  });
  await mkdir(".taste-skill/learning/fixes", { recursive: true });
  await writeFile(".taste-skill/learning/fixes/history.html", rendered);
  for (const width of [1440, 768, 390]) {
    await page.setViewportSize({ width, height: 1000 });
    expect(
      await page.evaluate(
        () => document.documentElement.scrollWidth <= innerWidth,
      ),
    ).toBe(true);
    await page.screenshot({
      path: `.taste-skill/learning/fixes/history-${width}.png`,
      fullPage: true,
    });
  }
  await page.emulateMedia({ colorScheme: "dark" });
  await page.screenshot({
    path: ".taste-skill/learning/fixes/history-dark.png",
    fullPage: true,
  });
  await page
    .getByRole("button", { name: "Delete conversation", exact: true })
    .click();
  await expect(
    page.getByText("Original customer site discussion", { exact: true }),
  ).toHaveCount(0);
  expect(
    (
      await page.request.get("/api/conversations/" + archived.conversationId, {
        headers,
      })
    ).status(),
  ).toBe(404);
});
