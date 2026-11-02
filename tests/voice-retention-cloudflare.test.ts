import {
  Response as ProviderResponse,
  WebSocketPair,
  type WebSocket,
} from "miniflare";
import { expect, it } from "vitest";
import { z } from "zod";
import { cloudflareWorkspace } from "./helpers/cloudflare";

const historySchema = z.object({
  complete: z.number(),
  excluded: z.number(),
  version: z.number(),
  items: z.array(
    z.object({
      speaker: z.string(),
      body: z.string(),
      start_ms: z.number(),
      end_ms: z.number(),
    }),
  ),
});
it("retains owner transcripts with learning paused through real private SQLite and honours exclusion, isolation and deletion", async () => {
  let sideband: WebSocket | undefined;
  let attachments = 0;
  const runtime = await cloudflareWorkspace(
    async (request) => {
      const path = new URL(request.url).pathname;
      await request.arrayBuffer();
      if (path.endsWith("/attach")) {
        attachments += 1;
        const pair = new WebSocketPair();
        sideband = pair[1];
        sideband.accept();
        return new ProviderResponse(null, { status: 101, webSocket: pair[0] });
      }
      if (path.endsWith("/hangup")) {
        sideband?.send(JSON.stringify({ type: "session.closed" }));
        return new ProviderResponse(null, { status: 200 });
      }
      expect(path).toBe("/v1/live/sessions");
      return ProviderResponse.json({
        session: { id: "live_fixture" },
        transport: { type: "webrtc", sdp: "v=0\r\na=fixture-answer\r\n" },
      });
    },
    {
      ENABLE_LIVE: "true",
      OPENAI_API_KEY: "fixture-key",
      RETAIN_VOICE_TRANSCRIPTS: "true",
      ENABLE_LEARNING: "false",
    },
  );
  try {
    const owner = await runtime.login();
    const business = z.object({ id: z.string() }).parse(
      await (
        await owner.request("/api/businesses", "POST", {
          name: "Transcript fixture",
          country: "IE",
        })
      ).json(),
    ).id;
    const operation = crypto.randomUUID();
    const start = (operation: string, excluded = false) =>
      owner.request(
        "/api/voice/sessions",
        "POST",
        {
          operation,
          sdp: "v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n",
          excludeLearning: excluded,
        },
        business,
      );
    expect((await start(operation)).status).toBe(201);
    expect(attachments).toBe(1);
    const delta = {
      type: "session.input_transcript.delta",
      event_id: "owner-one",
      delta: "Goodbye Margaret.",
      start_ms: 100,
      end_ms: 900,
    };
    sideband?.send(JSON.stringify(delta));
    sideband?.send(JSON.stringify(delta));
    sideband?.send(
      JSON.stringify({
        ...delta,
        type: "session.output_transcript.delta",
        event_id: "assistant-one",
        delta: "Bye for now.",
        start_ms: 1200,
        end_ms: 1800,
      }),
    );
    const history = async () =>
      historySchema.parse(
        await (
          await owner.request(
            `/api/conversations/${operation}`,
            "GET",
            undefined,
            business,
          )
        ).json(),
      );
    await expect.poll(async () => (await history()).items.length).toBe(2);
    expect((await history()).complete).toBe(0);
    expect(
      (
        await owner.request(
          `/api/voice/sessions/${operation}/end`,
          "POST",
          {},
          business,
        )
      ).status,
    ).toBe(200);
    await expect.poll(async () => (await history()).complete).toBe(1);
    const retained = await history();
    expect(retained.excluded).toBe(0);
    expect(retained.items).toMatchObject([
      {
        speaker: "owner",
        body: "Goodbye Margaret.",
        start_ms: 100,
        end_ms: 900,
      },
      {
        speaker: "assistant",
        body: "Bye for now.",
        start_ms: 1200,
        end_ms: 1800,
      },
    ]);
    const storage = await runtime.mf.unsafeGetDurableObjectStorage(
      "margaret-test",
      "BusinessWorkspace",
      { name: business },
    );
    for (const table of ["learning_sources", "learning_jobs"]) {
      expect(await storage.exec(`SELECT count(*) AS n FROM ${table}`)).toEqual([
        { n: 0 },
      ]);
    }
    await runtime.mf.unsafeEvictDurableObject(
      "margaret-test",
      "BusinessWorkspace",
      { name: business },
    );
    expect((await history()).items).toEqual(retained.items);
    const outsider = await runtime.login();
    expect(
      (
        await outsider.request(
          `/api/conversations/${operation}`,
          "GET",
          undefined,
          business,
        )
      ).status,
    ).toBe(403);
    expect(
      (
        await owner.request(
          `/api/conversations/${operation}`,
          "DELETE",
          { version: retained.version },
          business,
        )
      ).status,
    ).toBe(200);
    expect(
      (
        await owner.request(
          `/api/conversations/${operation}`,
          "GET",
          undefined,
          business,
        )
      ).status,
    ).toBe(404);
    sideband = undefined;
    const excluded = crypto.randomUUID();
    expect((await start(excluded, true)).status).toBe(201);
    expect(attachments).toBe(1);
    const excludedHistory = historySchema.parse(
      await (
        await owner.request(
          `/api/conversations/${excluded}`,
          "GET",
          undefined,
          business,
        )
      ).json(),
    );
    expect(excludedHistory).toMatchObject({
      excluded: 1,
      complete: 0,
      items: [],
    });
    expect(
      (
        await owner.request(
          `/api/voice/sessions/${excluded}/end`,
          "POST",
          {},
          business,
        )
      ).status,
    ).toBe(200);
  } finally {
    await runtime.close();
  }
}, 30000);
