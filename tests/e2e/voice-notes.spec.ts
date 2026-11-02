import { expect, test } from "@playwright/test";
import { z } from "zod";
import { signInBrowser } from "./browser-session";

test.beforeEach(signInBrowser);
test("reviewed call notes appear, update and leave the notebook when archived", async ({
  page,
}) => {
  const headers = {
    Origin: new URL(page.url()).origin,
    "X-Business-Id": await page.evaluate(
      () => localStorage.getItem("margaret.business") || "",
    ),
    "Idempotency-Key": crypto.randomUUID(),
  };
  const title = "Call note lifecycle";
  const job = z
    .object({
      id: z.string(),
      customer_id: z.string(),
      context_version: z.number(),
    })
    .parse(
      await (
        await page.request.post("/api/jobs", {
          headers,
          data: { customer: "Niamh Byrne", title },
        })
      ).json(),
    );
  const context = {
    jobId: job.id,
    customerId: job.customer_id,
    contextVersion: job.context_version,
  };
  const operation = crypto.randomUUID();
  const added = await page.request.post("/api/voice/notes", {
    headers,
    data: {
      operation,
      confirmed: true,
      change: { ...context, action: "add", text: "Gate is 90 cm wide." },
    },
  });
  expect(added.status()).toBe(200);
  const note = z
    .object({ id: z.string(), version: z.number() })
    .parse(await added.json());
  async function reopen() {
    await page.goto("/");
    await page.getByRole("button", { name: "Jobs", exact: true }).click();
    await page.getByRole("button").filter({ hasText: title }).click();
  }
  await reopen();
  await expect(
    page.getByText("Gate is 90 cm wide.", { exact: true }),
  ).toBeVisible();
  const update = {
    operation: crypto.randomUUID(),
    confirmed: true,
    change: {
      ...context,
      action: "update",
      noteId: note.id,
      version: note.version,
      text: "Gate is 95 cm wide. Bring the narrow wheelbarrow.",
    },
  };
  expect(
    (
      await page.request.post("/api/voice/notes", { headers, data: update })
    ).status(),
  ).toBe(200);
  expect(
    (
      await page.request.post("/api/voice/notes", { headers, data: update })
    ).status(),
  ).toBe(200);
  await reopen();
  await expect(page.getByText(update.change.text, { exact: true })).toHaveCount(
    1,
  );
  await expect(
    page.getByText("Gate is 90 cm wide.", { exact: true }),
  ).toHaveCount(0);
  expect(
    (
      await page.request.post("/api/voice/notes", {
        headers,
        data: {
          operation: crypto.randomUUID(),
          confirmed: true,
          change: {
            ...context,
            action: "archive",
            noteId: note.id,
            version: 2,
          },
        },
      })
    ).status(),
  ).toBe(200);
  await reopen();
  await expect(page.getByText(update.change.text, { exact: true })).toHaveCount(
    0,
  );
});
