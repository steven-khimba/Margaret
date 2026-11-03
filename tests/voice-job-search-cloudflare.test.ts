import { Response as ProviderResponse } from "miniflare";
import { expect, it } from "vitest";
import { z } from "zod";
import { cloudflareWorkspace } from "./helpers/cloudflare";

it("retrieves the voice window and archived keyword matches through private SQLite, with live membership checks", async () => {
  let instructions = "";
  const runtime = await cloudflareWorkspace(
    async (request) => {
      const payload: unknown = await request.json();
      const session = z
        .object({ session: z.object({ instructions: z.string() }) })
        .parse(payload);
      instructions = session.session.instructions;
      return ProviderResponse.json({
        session: { id: "live_job_search" },
        transport: { type: "webrtc", sdp: "v=0 fixture answer" },
      });
    },
    { ENABLE_LIVE: "true", OPENAI_API_KEY: "fixture-key" },
  );
  try {
    const owner = await runtime.login();
    const business = z.object({ id: z.string() }).parse(
      await (
        await owner.request("/api/businesses", "POST", {
          name: "Voice search",
          country: "IE",
        })
      ).json(),
    ).id;
    const create = async (title: string, scheduledAt: string) =>
      z
        .object({
          id: z.string(),
          customer_id: z.string(),
          context_version: z.number(),
          version: z.number(),
        })
        .parse(
          await (
            await owner.request(
              "/api/jobs",
              "POST",
              {
                title,
                customer: "Fixture customer",
                site: "Cork",
                trade: "tree_garden",
                scheduledAt,
                timeZone: "Europe/Dublin",
              },
              business,
            )
          ).json(),
        );
    const upcoming = await create(
      "Upcoming pruning",
      new Date(Date.now() + 86400000).toISOString(),
    );
    const accented = await owner.request(
      "/api/jobs",
      "POST",
      {
        title: "Oak pruning",
        customer: "SÍNEAD O’BRIEN",
        site: "Cork",
        trade: "tree_garden",
      },
      business,
    );
    expect(accented.status).toBe(201);
    const accentMatches = await owner.request(
      "/api/voice/jobs/search",
      "POST",
      {
        terms: ["sinead", "o'brien"],
        scheduledFrom: null,
        scheduledBefore: null,
        includeArchived: true,
        offset: 0,
      },
      business,
    );
    expect(accentMatches.status).toBe(200);
    expect(await accentMatches.json()).toMatchObject({
      total: 1,
      jobs: [{ customer: "SÍNEAD O’BRIEN" }],
    });
    const old = await create("Historic tree removal", "2026-08-12T09:00:00Z");
    expect(
      (
        await owner.request(
          `/api/jobs/${old.id}/notes`,
          "POST",
          {
            customerId: old.customer_id,
            contextVersion: old.context_version,
            text: "Cut down the oak tree beside the gate.",
          },
          business,
        )
      ).status,
    ).toBe(201);
    expect(
      (
        await owner.request(
          `/api/jobs/${old.id}/archive`,
          "POST",
          {
            operation: crypto.randomUUID(),
            customerId: old.customer_id,
            contextVersion: old.context_version,
            version: old.version,
            archived: true,
          },
          business,
        )
      ).status,
    ).toBe(200);
    const filters = {
      terms: ["Cork", "oak"],
      scheduledFrom: "2026-08-01T00:00:00Z",
      scheduledBefore: "2026-09-01T00:00:00Z",
      includeArchived: true,
      offset: 0,
    };
    const found = await owner.request(
      "/api/voice/jobs/search",
      "POST",
      filters,
      business,
    );
    expect(found.status).toBe(200);
    expect(found.headers.get("Cache-Control")).toBe("no-store");
    expect(await found.json()).toMatchObject({
      total: 1,
      nextOffset: null,
      jobs: [
        {
          id: old.id,
          customer_id: old.customer_id,
          noteExcerpts: ["Cut down the oak tree beside the gate."],
        },
      ],
    });
    const start = await owner.request(
      "/api/voice/sessions",
      "POST",
      {
        operation: crypto.randomUUID(),
        sdp: "v=0 fixture offer",
        jobSearch: true,
      },
      business,
    );
    expect(start.status).toBe(201);
    expect(instructions).toContain(upcoming.id);
    expect(instructions).not.toContain(old.id);
    const other = await runtime.login();
    const otherBusiness = z.object({ id: z.string() }).parse(
      await (
        await other.request("/api/businesses", "POST", {
          name: "Other workspace",
          country: "IE",
        })
      ).json(),
    ).id;
    expect(
      await (
        await other.request(
          "/api/voice/jobs/search",
          "POST",
          filters,
          otherBusiness,
        )
      ).json(),
    ).toMatchObject({ total: 0, jobs: [] });
    expect(
      (await other.request("/api/voice/jobs/search", "POST", filters, business))
        .status,
    ).toBe(403);
    await runtime.directory
      .prepare("INSERT INTO memberships VALUES(?,?, 'crew')")
      .bind(business, other.user.id)
      .run();
    expect(
      (await other.request("/api/voice/jobs/search", "POST", filters, business))
        .status,
    ).toBe(403);
    await runtime.directory
      .prepare(
        "UPDATE memberships SET role='admin' WHERE business_id=? AND user_id=?",
      )
      .bind(business, other.user.id)
      .run();
    expect(
      (await other.request("/api/voice/jobs/search", "POST", filters, business))
        .status,
    ).toBe(200);
    await runtime.directory
      .prepare("DELETE FROM memberships WHERE business_id=? AND user_id=?")
      .bind(business, other.user.id)
      .run();
    expect(
      (await other.request("/api/voice/jobs/search", "POST", filters, business))
        .status,
    ).toBe(403);
    expect(
      (
        await runtime.mf.dispatchFetch(
          runtime.origin + "/api/voice/jobs/search",
          {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify(filters),
          },
        )
      ).status,
    ).toBe(401);
  } finally {
    await runtime.close();
  }
});
