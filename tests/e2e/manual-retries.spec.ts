import { test, expect } from "@playwright/test";
import { signInBrowser } from "./browser-session";
import { required } from "../../packages/domain/src/required";
import { z } from "zod";

test.beforeEach(signInBrowser);

test("a late customer-link refresh cannot rebind wording in an already open quote form", async ({
  page,
}) => {
  const headers = {
    Origin: new URL(page.url()).origin,
    "X-Business-Id": await page.evaluate(
      () => localStorage.getItem("margaret.business") || "",
    ),
    "Idempotency-Key": crypto.randomUUID(),
  };
  const other = z.object({ customer_id: z.string() }).parse(
    await (
      await page.request.post("/api/jobs", {
        headers,
        data: {
          customer: "Late replacement",
          title: "Late callback fixture",
        },
      })
    ).json(),
  );
  await page.getByRole("button", { name: "New enquiry" }).click();
  await page
    .getByLabel("Customer name", { exact: true })
    .fill("Original before refresh");
  await page.getByLabel("Work requested").fill("Frozen quote selection");
  await page.getByRole("button", { name: "Save enquiry" }).click();
  await page.getByText("Customer record", { exact: true }).click();
  await page.getByLabel("Link this job to").selectOption(other.customer_id);
  let release = () => {};
  const held = new Promise<void>((resolve) => {
    release = resolve;
  });
  let linked = false;
  await page.route("**/api/jobs/*/customer", async (route) => {
    const response = await route.fetch();
    expect(response.status()).toBe(200);
    linked = true;
    await held;
    await route.fulfill({ response });
  });
  await page.getByRole("button", { name: "Confirm customer link" }).click();
  await expect.poll(() => linked).toBe(true);
  await page.getByRole("button", { name: "Prepare quote" }).click();
  await page
    .getByLabel("Work description")
    .fill("Wording entered for the original customer");
  await page.getByLabel("Unit price (EUR)").fill("100");
  release();
  // The notebook remounts when its refreshed customer binding arrives.
  await expect(page.locator(".detail-grid details")).not.toHaveAttribute(
    "open",
    "",
  );
  await page.getByRole("button", { name: "Send to approvals" }).click();
  await expect(page.getByRole("alert")).toContainText("customer changed");
  await expect(page.getByLabel("Work description")).toHaveValue(
    "Wording entered for the original customer",
  );
});

test("enquiry and note saves recover the committed record after a lost response", async ({
  page,
}) => {
  const jobs: { key: string; id: string }[] = [];
  await page.route("**/api/jobs", async (route) => {
    if (route.request().method() !== "POST") {
      await route.continue();
      return;
    }
    const response = await route.fetch();
    expect(response.status()).toBe(201);
    jobs.push({
      key: required(route.request().headers()["idempotency-key"]),
      id: z.object({ id: z.string() }).parse(await response.json()).id,
    });
    if (jobs.length === 1) {
      await route.abort("failed");
    } else {
      await route.fulfill({ response });
    }
  });
  await page.getByRole("button", { name: "New enquiry" }).click();
  await page
    .getByLabel("Customer name", { exact: true })
    .fill("Save retry fixture");
  await page.getByLabel("Work requested").fill("One enquiry after retry");
  await page.getByRole("button", { name: "Save enquiry" }).click();
  await expect(page.getByRole("alert")).toBeVisible();
  await page.getByRole("button", { name: "Save enquiry" }).click();
  await expect(
    page.getByRole("button", { name: "Prepare quote" }),
  ).toBeVisible();
  expect(jobs).toHaveLength(2);
  expect(jobs[1]).toEqual(jobs[0]);

  const notes: { key: string; id: string }[] = [];
  await page.route("**/api/jobs/*/notes", async (route) => {
    const response = await route.fetch();
    expect(response.status()).toBe(201);
    notes.push({
      key: required(route.request().headers()["idempotency-key"]),
      id: z.object({ id: z.string() }).parse(await response.json()).id,
    });
    if (notes.length === 1) {
      await route.abort("failed");
    } else {
      await route.fulfill({ response });
    }
  });
  await page
    .getByLabel("Site note", { exact: true })
    .fill("Only one saved note");
  await page.getByRole("button", { name: "Save note", exact: true }).click();
  await expect(page.getByRole("alert")).toBeVisible();
  await page.getByRole("button", { name: "Save note", exact: true }).click();
  await expect(
    page.locator(".note").filter({ hasText: "Only one saved note" }),
  ).toHaveCount(1);
  expect(notes).toHaveLength(2);
  expect(notes[1]).toEqual(notes[0]);
  await expect(page.getByLabel("Site note", { exact: true })).toBeEmpty();

  // A confirmed save must clear the submitted text even if refreshing the job fails.
  await page.route(`**/api/jobs/${required(jobs[0]).id}`, async (route) => {
    await route.abort("failed");
  });
  await page
    .getByLabel("Site note", { exact: true })
    .fill("Save succeeded; refresh failed");
  await page.getByRole("button", { name: "Save note", exact: true }).click();
  await expect(page.getByRole("alert")).toBeVisible();
  await expect(page.getByLabel("Site note", { exact: true })).toBeEmpty();
  expect(notes[2]?.key).not.toBe(notes[0]?.key);
});

test("an open quote form retains its original customer binding after another request relinks the job", async ({
  page,
}) => {
  await page.getByRole("button", { name: "New enquiry" }).click();
  await page
    .getByLabel("Customer name", { exact: true })
    .fill("Original quote customer");
  await page.getByLabel("Work requested").fill("Stale quote form");
  await page.getByRole("button", { name: "Save enquiry" }).click();
  await page.getByRole("button", { name: "Prepare quote" }).click();
  await page
    .getByLabel("Work description")
    .fill("Private original customer wording");
  await page.getByLabel("Unit price (EUR)").fill("100");
  const headers = {
    Origin: new URL(page.url()).origin,
    "X-Business-Id": await page.evaluate(
      () => localStorage.getItem("margaret.business") || "",
    ),
  };
  const bootstrap = z
    .object({
      jobs: z.array(
        z.object({ id: z.string(), title: z.string(), version: z.number() }),
      ),
    })
    .parse(
      await (await page.request.get("/api/bootstrap", { headers })).json(),
    );
  const original = required(
    bootstrap.jobs.find((job) => job.title === "Stale quote form"),
  );
  const other = z.object({ customer_id: z.string() }).parse(
    await (
      await page.request.post("/api/jobs", {
        headers: { ...headers, "Idempotency-Key": crypto.randomUUID() },
        data: { customer: "Replacement customer", title: "Replacement job" },
      })
    ).json(),
  );
  expect(
    (
      await page.request.post(`/api/jobs/${original.id}/customer`, {
        headers,
        data: { customerId: other.customer_id, version: original.version },
      })
    ).status(),
  ).toBe(200);
  await page.getByRole("button", { name: "Send to approvals" }).click();
  await expect(page.getByRole("alert")).toContainText("customer changed");
  await expect(page.getByLabel("Work description")).toHaveValue(
    "Private original customer wording",
  );
  const detail = z
    .object({ quotes: z.array(z.unknown()) })
    .parse(
      await (
        await page.request.get(`/api/jobs/${original.id}`, { headers })
      ).json(),
    );
  expect(detail.quotes).toHaveLength(0);
});
