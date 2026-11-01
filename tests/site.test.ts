import { it, expect } from "vitest";
import site from "../apps/site/worker";
const assets = {
  fetch: async () =>
    new Response('<!doctype html><script>document.title="Margaret";</script>', {
      headers: { "Content-Type": "text/html" },
    }),
};
it("public hosting denies business API access without touching assets", async () => {
  let called = false;
  const response = await site.fetch(
    new Request("https://margaret.khimba.ai/api/bootstrap"),
    {
      ASSETS: {
        fetch: async () => {
          called = true;
          return new Response("private");
        },
      },
    },
  );
  expect(response.status).toBe(503);
  expect(called).toBe(false);
  expect(response.headers.get("cache-control")).toBe("no-store");
});
it("serves the site with hashed script CSP and security headers", async () => {
  const response = await site.fetch(
    new Request("https://margaret.khimba.ai/"),
    { ASSETS: assets },
  );
  expect(response.status).toBe(200);
  expect(response.headers.get("content-security-policy")).toContain(
    "script-src 'self' 'sha256-",
  );
  expect(response.headers.get("content-security-policy")).not.toContain(
    "script-src 'self' 'unsafe-inline'",
  );
  expect(response.headers.get("x-frame-options")).toBe("DENY");
  expect(await response.text()).toContain("Margaret");
});
it("routes app access to an honest pilot status page", async () => {
  const response = await site.fetch(
    new Request("https://margaret.khimba.ai/app"),
    { ASSETS: assets },
  );
  expect(response.status).toBe(302);
  expect(response.headers.get("location")).toBe(
    "https://margaret.khimba.ai/workspace",
  );
});
it("HEAD retains GET security policy without a response body", async () => {
  const html = '<script>document.title="Margaret";</script>';
  const env = {
    ASSETS: {
      fetch: async (request: Request) =>
        new Response(request.method === "HEAD" ? null : html, {
          headers: { "Content-Type": "text/html" },
        }),
    },
  };
  const get = await site.fetch(new Request("https://margaret.khimba.ai/"), env);
  const head = await site.fetch(
    new Request("https://margaret.khimba.ai/", { method: "HEAD" }),
    env,
  );
  expect(head.headers.get("content-security-policy")).toBe(
    get.headers.get("content-security-policy"),
  );
  expect(await head.text()).toBe("");
});
