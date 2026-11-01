import { afterEach, expect, it, vi } from "vitest";
import { z } from "zod";
import { createRetryableRequest } from "../apps/web/src/client";

afterEach(() => {
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

it("retains uncertain operations through invalid responses and scopes them to the business", async () => {
  let business = "one";
  vi.stubGlobal("localStorage", { getItem: () => business });
  const keys: string[] = [];
  let malformed = true;
  vi.spyOn(globalThis, "fetch").mockImplementation(async (_input, init) => {
    keys.push(new Headers(init?.headers).get("Idempotency-Key") || "");
    return Response.json(
      malformed ? { incomplete: true } : { text: "Saved result" },
    );
  });
  const request = createRetryableRequest();
  const input = { message: "Unchanged request" };
  const parse = (value: unknown) => z.object({ text: z.string() }).parse(value);
  await expect(request("/assistant", input, parse)).rejects.toThrow();
  business = "two";
  await expect(request("/assistant", input, parse)).rejects.toThrow();
  expect(keys[1]).not.toBe(keys[0]);
  business = "one";
  malformed = false;
  await expect(request("/assistant", input, parse)).resolves.toEqual({
    text: "Saved result",
  });
  expect(keys[2]).toBe(keys[0]);
  await request("/assistant", input, parse);
  expect(keys[3]).not.toBe(keys[0]);
});
