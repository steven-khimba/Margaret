import { test, expect } from "@playwright/test";
import { z } from "zod";

test("native provider retries preserve the handoff through failure and recovery", async ({
  page,
}) => {
  const state = "s".repeat(32),
    challenge = "c".repeat(43);
  let signedIn = false;
  let attempt = 0;
  await page.route("**/auth/session", (route) =>
    route.fulfill({
      json: signedIn
        ? { user: { id: "test-user", email: "test@example.test" } }
        : null,
    }),
  );
  await page.route("**/auth/sign-in/social", async (route) => {
    const body = z
      .object({ callbackURL: z.string(), errorCallbackURL: z.string() })
      .parse(route.request().postDataJSON());
    for (const raw of [body.callbackURL, body.errorCallbackURL]) {
      const url = new URL(raw);
      expect(url.searchParams.get("native")).toBe("1");
      expect(url.searchParams.get("state")).toBe(state);
      expect(url.searchParams.get("challenge")).toBe(challenge);
      expect(url.searchParams.has("error")).toBe(false);
    }
    expect(new URL(body.callbackURL).searchParams.has("signin")).toBe(false);
    expect(new URL(body.errorCallbackURL).searchParams.get("signin")).toBe(
      "failed",
    );
    attempt++;
    signedIn = attempt === 2;
    await route.fulfill({
      json: { url: signedIn ? body.callbackURL : body.errorCallbackURL },
    });
  });
  await page.goto(
    `/?native=1&state=${state}&challenge=${challenge}&signin=failed&error=provider_error`,
  );
  await page.getByRole("button", { name: "Continue with Google" }).click();
  await expect(page).toHaveURL(new RegExp("signin=failed$"));
  await page.getByRole("button", { name: "Continue with Google" }).click();
  await expect(
    page.getByRole("button", { name: "Continue to Margaret", exact: true }),
  ).toBeVisible();
  await expect(
    page.getByRole("heading", { name: "Your business" }),
  ).toHaveCount(0);
});
