import { readFile, mkdir, writeFile } from "node:fs/promises";
import { expect, test } from "@playwright/test";
import { jobRecord } from "../../packages/domain/src/contracts";
import { signInBrowser } from "./browser-session";

test.beforeEach(signInBrowser);
test("a native-style attachment-only note is readable and downloads exact bytes in the notebook", async ({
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
        data: { customer: "Public venue", title: "Gate attachment journey" },
      })
    ).json(),
  );
  const data = Buffer.from(
    "Gate clear width: 90 cm\nBring a narrow wheelbarrow.\n",
  );
  const input = {
    customerId: job.customer_id,
    contextVersion: job.context_version,
    text: "",
    attachments: [
      {
        id: crypto.randomUUID(),
        name: "Gate measurements.txt",
        contentType: "text/plain",
        byteCount: data.length,
        dataBase64: data.toString("base64"),
      },
    ],
  };
  const response = await page.request.post(`/api/jobs/${job.id}/notes`, {
    headers,
    data: input,
  });
  expect(response.status()).toBe(201);
  const repeat = await page.request.post(`/api/jobs/${job.id}/notes`, {
    headers,
    data: input,
  });
  expect(await repeat.json()).toEqual(await response.json());
  await page.goto("/");
  await page.getByRole("button", { name: "Jobs", exact: true }).click();
  await page.getByRole("button").filter({ hasText: job.title }).click();
  const attachment = page.getByRole("button", {
    name: "Gate measurements.txt",
    exact: true,
  });
  await expect(attachment).toHaveCount(1);
  await mkdir(".taste-skill/note-attachments/web", { recursive: true });
  for (const width of [1440, 768, 390]) {
    await page.setViewportSize({ width, height: 1000 });
    await page.screenshot({
      path: `.taste-skill/note-attachments/web/notebook-${width}.png`,
      fullPage: true,
    });
  }
  await page.emulateMedia({ colorScheme: "dark" });
  await expect(attachment).toHaveCSS("background-color", "rgb(28, 28, 30)");
  await expect(attachment).toHaveCSS("color", "rgb(245, 245, 247)");
  await page.screenshot({
    path: ".taste-skill/note-attachments/web/notebook-dark.png",
    fullPage: true,
  });
  await page.emulateMedia({ colorScheme: "light" });
  const css = (await page.locator("style").allTextContents()).join("\n");
  const markup = await page.locator("#root").innerHTML();
  await writeFile(
    ".taste-skill/note-attachments/web/notebook.html",
    `<!doctype html><html lang="en"><meta name="viewport" content="width=device-width, initial-scale=1"><style>${css}</style><body>${markup}</body></html>`,
  );
  const downloading = page.waitForEvent("download");
  await attachment.click();
  const download = await downloading;
  expect(download.suggestedFilename()).toBe("Gate measurements.txt");
  const downloadedPath = await download.path();
  if (!downloadedPath) {
    throw new Error("The download did not produce a local file");
  }
  expect(await readFile(downloadedPath)).toEqual(data);
  await page.reload();
  await page.getByRole("button", { name: "Jobs", exact: true }).click();
  await page.getByRole("button").filter({ hasText: job.title }).click();
  await expect(
    page.getByRole("button", { name: "Gate measurements.txt", exact: true }),
  ).toHaveCount(1);
});
