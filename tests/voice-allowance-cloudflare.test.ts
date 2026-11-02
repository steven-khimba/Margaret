import { Response as ProviderResponse } from "miniflare";
import { expect, it } from "vitest";
import { z } from "zod";
import { cloudflareWorkspace } from "./helpers/cloudflare";

it("applies the configured voice cap in private workspaces across eviction and isolates business usage", async () => {
  let starts = 0;
  const runtime = await cloudflareWorkspace(
    async (request) => {
      const path = new URL(request.url).pathname;
      await request.arrayBuffer();
      if (path === "/v1/live/sessions/live_fixture/hangup") {
        return new ProviderResponse(null, { status: 200 });
      }
      expect(path).toBe("/v1/live/sessions");
      starts += 1;
      if (starts === 3) {
        return ProviderResponse.json({
          session: { id: "live_fixture" },
          transport: { type: "webrtc", sdp: "v=0\r\na=fixture-answer\r\n" },
        });
      }
      return new ProviderResponse(null, { status: 503 });
    },
    {
      ENABLE_LIVE: "true",
      OPENAI_API_KEY: "fixture-key",
      VOICE_MONTHLY_START_CAP: "3",
    },
  );
  try {
    const account = await runtime.login();
    const business = z.object({ id: z.string() }).parse(
      await (
        await account.request("/api/businesses", "POST", {
          name: "Voice allowance fixture",
          country: "IE",
        })
      ).json(),
    ).id;
    const start = () =>
      account.request(
        "/api/voice/sessions",
        "POST",
        {
          operation: crypto.randomUUID(),
          sdp: "v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n",
          excludeLearning: true,
        },
        business,
      );
    for (let attempt = 0; attempt < 2; attempt += 1) {
      const rejected = await start();
      expect(rejected.status).toBe(503);
      expect(await rejected.text()).toContain("could not be connected");
    }
    expect(starts).toBe(2);
    const connected = await start();
    expect(connected.status).toBe(201);
    const { operation } = z
      .object({ operation: z.uuid() })
      .parse(await connected.json());
    const ended = await account.request(
      `/api/voice/sessions/${operation}/end`,
      "POST",
      {},
      business,
    );
    expect(ended.status).toBe(200);
    expect(await ended.json()).toEqual({ ended: true });
    const beforeEviction = await start();
    expect(beforeEviction.status).toBe(403);
    expect(await beforeEviction.text()).toContain("pilot calling allowance");
    await runtime.mf.unsafeEvictDurableObject(
      "margaret-test",
      "BusinessWorkspace",
      { name: business },
    );
    const reopened = await account.request(
      "/api/bootstrap",
      "GET",
      undefined,
      business,
    );
    expect(reopened.status).toBe(200);
    await reopened.arrayBuffer();
    const blocked = await start();
    expect(blocked.status).toBe(403);
    expect(await blocked.text()).toContain("pilot calling allowance");
    expect(starts).toBe(3);
    const other = await runtime.login();
    const otherBusiness = z.object({ id: z.string() }).parse(
      await (
        await other.request("/api/businesses", "POST", {
          name: "Separate voice allowance fixture",
          country: "IE",
        })
      ).json(),
    ).id;
    expect(
      (
        await other.request(
          "/api/voice/sessions",
          "POST",
          {
            operation: crypto.randomUUID(),
            sdp: "v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n",
            excludeLearning: true,
          },
          otherBusiness,
        )
      ).status,
    ).toBe(503);
    expect(starts).toBe(4);
  } finally {
    await runtime.close();
  }
}, 30000);
