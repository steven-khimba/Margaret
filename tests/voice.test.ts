import { afterEach, describe, expect, it, vi } from "vitest";
import { VoiceCalls, type VoiceStorage } from "../apps/api/src/voice-calls";
import { createApp } from "../apps/api/src/server";
import { workspace } from "./helpers/workspace";

afterEach(() => vi.restoreAllMocks());
const offer = "v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n";
const providerReply = () =>
  Response.json({
    session: { id: "live_test" },
    transport: { type: "webrtc", sdp: offer + "a=answer\r\n" },
  });
function fixture(
  provider: typeof fetch = async () => providerReply(),
  monthlyStartCap?: string,
) {
  let state: unknown;
  let time = Date.parse("2026-11-01T12:00:00Z");
  const alarms: number[] = [];
  const storage: VoiceStorage = {
    read: async () => structuredClone(state),
    write: async (value) => {
      state = structuredClone(value);
    },
    schedule: async (when) => {
      alarms.push(when);
    },
  };
  const config = {
    key: "fixture-key",
    enabled: "true",
    monthlyStartCap,
    fetch: provider,
    now: () => time,
  };
  return {
    calls: new VoiceCalls(storage, config),
    restart: (cap = monthlyStartCap) =>
      new VoiceCalls(storage, { ...config, monthlyStartCap: cap }),
    advance: (ms: number) => {
      time += ms;
    },
    alarms,
  };
}

describe("Bounded native voice calls", () => {
  it("keeps credentials and client configuration server-side and deduplicates an accepted start", async () => {
    const provider = vi.fn<typeof fetch>(async () => providerReply());
    const { calls, alarms } = fixture(provider);
    const operation = crypto.randomUUID();
    const answer = await calls.create(
      "owner",
      operation,
      offer,
      "fixture context",
    );
    expect(
      await calls.create("owner", operation, offer, "changed data"),
    ).toEqual(answer);
    expect(provider).toHaveBeenCalledTimes(1);

    const body: unknown = JSON.parse(String(provider.mock.calls[0]?.[1]?.body));
    expect(body).toMatchObject({
      session: {
        store: false,
        model: "gpt-live-1",
        audio: { output: { voice: "willow" } },
        client: {
          data_channel: {
            allowed_client_events: [
              "session.close",
              "session.commentary.append",
              "response.item.create",
              "response.create",
            ],
          },
        },
        delegation: {
          responses: {
            model: "gpt-6-astra",
            reasoning: { effort: "medium" },
            parallel_tool_calls: false,
            tools: [{ name: "prepare_job", strict: true }],
          },
        },
      },
    });
    expect(JSON.stringify(answer)).not.toContain("fixture-key");
    // The initial reservation and cached-start reconciliation both arm the same deadline.
    expect(alarms).toEqual([
      Date.parse("2026-11-01T12:10:00Z"),
      Date.parse("2026-11-01T12:10:00Z"),
    ]);
    await expect(
      calls.create("owner", operation, offer, "fixture context", true),
    ).rejects.toThrow("reference already used");
    await expect(calls.create("other", operation, offer, "")).rejects.toThrow(
      "reference already used",
    );
  });

  it("reserves before provider work and closes a call cancelled during creation", async () => {
    let resolve: (response: Response) => void = () => {};
    const pending = new Promise<Response>((done) => {
      resolve = done;
    });
    const provider = vi.fn<typeof fetch>(async (url) =>
      String(url).endsWith("/hangup")
        ? new Response(null, { status: 200 })
        : pending,
    );
    const { calls } = fixture(provider);
    const operation = crypto.randomUUID();
    const starting = calls.create("owner", operation, offer, "");
    const outcome = expect(starting).rejects.toThrow("cancelled");
    await vi.waitFor(() => expect(provider).toHaveBeenCalledTimes(1));
    await expect(
      calls.create("owner", crypto.randomUUID(), offer, ""),
    ).rejects.toThrow("already open");
    expect(await calls.stop("owner", operation)).toEqual({ ended: false });
    resolve(providerReply());
    await outcome;
    expect(String(provider.mock.calls[1]?.[0])).toMatch(/live_test\/hangup$/);
    expect(await calls.stop("owner", operation)).toEqual({ ended: true });
  });

  it("preserves unknown outcomes across restart and never repeats the provider creation", async () => {
    const provider = vi.fn<typeof fetch>(async () => {
      throw new Error("connection lost");
    });
    const f = fixture(provider);
    const operation = crypto.randomUUID();
    await expect(f.calls.create("owner", operation, offer, "")).rejects.toThrow(
      "No automatic retry",
    );
    await expect(
      f.restart().create("owner", operation, offer, ""),
    ).rejects.toThrow("already started");
    expect(provider).toHaveBeenCalledTimes(1);
  });

  it("uses the persisted deadline to end calls after object restart", async () => {
    const provider = vi.fn<typeof fetch>(async (url) =>
      String(url).endsWith("/hangup")
        ? new Response(null, { status: 200 })
        : providerReply(),
    );
    const f = fixture(provider);
    await f.calls.create("owner", crypto.randomUUID(), offer, "");
    f.advance(600_001);
    await f.restart().expire();
    expect(provider).toHaveBeenCalledTimes(2);
    expect(String(provider.mock.calls[1]?.[0])).toMatch(/\/hangup$/);
  });

  it.each(["start", "hangup"] as const)(
    "still aborts a stalled provider %s and preserves its unknown outcome",
    async (stage) => {
      vi.useFakeTimers();
      try {
        const provider = vi.fn<typeof fetch>(async (url, init) => {
          if (stage === "hangup" && !String(url).endsWith("/hangup")) {
            return providerReply();
          }
          return new Promise<Response>((_, reject) => {
            init?.signal?.addEventListener("abort", () =>
              reject(new Error("timed out")),
            );
          });
        });
        const f = fixture(provider);
        const operation = crypto.randomUUID();
        if (stage === "hangup") {
          await f.calls.create("owner", operation, offer, "");
        }
        const pending =
          stage === "start"
            ? f.calls.create("owner", operation, offer, "")
            : f.calls.stop("owner", operation);
        const outcome = expect(pending).rejects.toThrow(
          stage === "start"
            ? "No automatic retry"
            : "disconnect could not be confirmed",
        );
        await vi.waitFor(() =>
          expect(provider).toHaveBeenCalledTimes(stage === "start" ? 1 : 2),
        );
        await vi.advanceTimersByTimeAsync(stage === "start" ? 25_000 : 15_000);
        await outcome;
        await expect(
          f.restart().create("owner", crypto.randomUUID(), offer, ""),
        ).rejects.toThrow("already open");
        expect(vi.getTimerCount()).toBe(0);
      } finally {
        vi.useRealTimers();
      }
    },
  );

  it("retries uncertain hangups through the alarm and blocks another call meanwhile", async () => {
    let rejectHangup = true;
    const provider = vi.fn<typeof fetch>(async (url) =>
      String(url).endsWith("/hangup")
        ? new Response(null, { status: rejectHangup ? 503 : 200 })
        : providerReply(),
    );
    const f = fixture(provider),
      operation = crypto.randomUUID();
    await f.calls.create("owner", operation, offer, "");
    await expect(f.calls.stop("owner", operation)).rejects.toThrow(
      "disconnect could not be confirmed",
    );
    await expect(
      f.calls.create("owner", crypto.randomUUID(), offer, ""),
    ).rejects.toThrow("already open");
    rejectHangup = false;
    // The retry alarm must reconcile an ending call before its original deadline.
    f.advance(30_001);
    await f.restart().expire();
    expect(provider).toHaveBeenCalledTimes(3);
    expect(await f.calls.stop("owner", operation)).toEqual({ ended: true });
    expect(provider).toHaveBeenCalledTimes(3);
  });

  it("rejects another caller's hangup and caps provider starts even across restarts", async () => {
    const provider: typeof fetch = async (url) =>
      String(url).endsWith("/hangup")
        ? new Response(null, { status: 200 })
        : providerReply();
    const f = fixture(provider);
    for (let i = 0; i < 10; i += 1) {
      const operation = crypto.randomUUID();
      await f.calls.create("owner", operation, offer, "");
      await expect(f.calls.stop("intruder", operation)).rejects.toThrow(
        "another person",
      );
      await f.calls.stop("owner", operation);
    }
    await expect(
      f.restart().create("owner", crypto.randomUUID(), offer, ""),
    ).rejects.toThrow("allowance");
  });

  it("closes a known provider session if its answer is malformed", async () => {
    const provider = vi.fn<typeof fetch>(async (url) =>
      String(url).endsWith("/hangup")
        ? new Response(null, { status: 200 })
        : Response.json({ session: { id: "live_malformed" } }),
    );
    const { calls } = fixture(provider);
    await expect(
      calls.create("owner", crypto.randomUUID(), offer, ""),
    ).rejects.toThrow("could not be connected");
    expect(String(provider.mock.calls[1]?.[0])).toMatch(
      /live_malformed\/hangup$/,
    );
  });

  it("raises the monthly cap without resetting usage or counting replayed starts twice", async () => {
    const provider = vi.fn<typeof fetch>(async (url) =>
      String(url).endsWith("/hangup")
        ? new Response(null, { status: 200 })
        : providerReply(),
    );
    const f = fixture(provider);
    for (let i = 0; i < 10; i += 1) {
      const operation = crypto.randomUUID();
      await f.calls.create("owner", operation, offer, "");
      await f.calls.stop("owner", operation);
    }
    const calls = f.restart("12");
    const operation = crypto.randomUUID();
    const answer = await calls.create("owner", operation, offer, "");
    expect(await calls.create("owner", operation, offer, "")).toEqual(answer);
    await calls.stop("owner", operation);
    const last = crypto.randomUUID();
    await calls.create("owner", last, offer, "");
    await calls.stop("owner", last);
    await expect(
      f.restart("12").create("owner", crypto.randomUUID(), offer, ""),
    ).rejects.toThrow("allowance");
    await expect(
      f.restart("10").create("owner", crypto.randomUUID(), offer, ""),
    ).rejects.toThrow("allowance");
    expect(provider).toHaveBeenCalledTimes(24);
    f.advance(30 * 86_400_000);
    await expect(
      f.restart("12").create("owner", crypto.randomUUID(), offer, ""),
    ).resolves.toMatchObject({ operation: expect.any(String) });
  });

  it.each([undefined, "", "0", "-1", "10.5", "1001", "Infinity", "invalid"])(
    "keeps the default bound for invalid setting %s and counts rejected attempts",
    async (cap) => {
      const provider = vi.fn<typeof fetch>(
        async () => new Response(null, { status: 503 }),
      );
      const f = fixture(provider, cap);
      for (let i = 0; i < 10; i += 1) {
        await expect(
          f.calls.create("owner", crypto.randomUUID(), offer, ""),
        ).rejects.toThrow("could not be connected");
      }
      await expect(
        f.restart().create("owner", crypto.randomUUID(), offer, ""),
      ).rejects.toThrow("allowance");
      expect(provider).toHaveBeenCalledTimes(10);
    },
  );

  it("reports unavailable without credentials and keeps voice routes authenticated and tenant-scoped", async () => {
    const f = await workspace();
    try {
      const voice = fixture().calls;
      const app = createApp({
        db: f.db,
        local: true,
        env: {},
        publicUrl: "http://localhost",
        authenticate: async () => "local-owner",
        voice,
      });
      expect((await f.request("/api/voice")).status).toBe(200);
      expect(await (await f.request("/api/voice")).json()).toEqual({
        available: false,
      });
      expect(
        (
          await f.request("/api/voice/sessions", "POST", {
            operation: crypto.randomUUID(),
            sdp: offer,
          })
        ).status,
      ).toBe(503);
      const bad = await app.request("http://localhost/api/voice", {
        headers: {
          Authorization: "Bearer fixture",
          "X-Business-Id": "other-business",
        },
      });
      expect(bad.status).toBe(403);
      const anonymous = createApp({
        db: f.db,
        local: true,
        env: {},
        publicUrl: "http://localhost",
        authenticate: async () => null,
        voice,
      });
      expect(
        (await anonymous.request("http://localhost/api/voice")).status,
      ).toBe(401);
    } finally {
      await f.close();
    }
  });

  it("accepts only the office caller's offer and retrieves scoped saved context", async () => {
    const f = await workspace();
    try {
      const job = await f.createJob();
      await f.request(`/api/jobs/${job.id}/notes`, "POST", {
        text: "Two coats on the stairs",
        customerId: job.customer_id,
        contextVersion: job.context_version,
      });
      const provider = vi.fn<typeof fetch>(async () => providerReply());
      const app = createApp({
        db: f.db,
        local: true,
        env: {},
        publicUrl: "http://localhost",
        authenticate: async () => "local-owner",
        voice: fixture(provider).calls,
      });
      const request = (body: unknown) =>
        app.request("http://localhost/api/voice/sessions", {
          method: "POST",
          headers: {
            Authorization: "Bearer fixture",
            "Content-Type": "application/json",
          },
          body: JSON.stringify(body),
        });
      expect(
        (
          await request({
            operation: crypto.randomUUID(),
            sdp: offer,
            model: "client-chosen",
          })
        ).status,
      ).toBe(400);
      expect(provider).not.toHaveBeenCalled();
      const response = await request({
        operation: crypto.randomUUID(),
        sdp: offer,
        addressLookup: true,
        weatherLookup: true,
        spokenEircode: true,
        codeCapture: true,
        context: {
          jobId: job.id,
          customerId: job.customer_id,
          contextVersion: job.context_version,
        },
      });
      expect(response.status).toBe(201);
      expect(String(provider.mock.calls[0]?.[1]?.body)).toContain(
        "Two coats on the stairs",
      );
      expect(String(provider.mock.calls[0]?.[1]?.body)).toContain(
        "lookup_eircode",
      );
      expect(String(provider.mock.calls[0]?.[1]?.body)).toContain(
        "get_weather",
      );
      expect(String(provider.mock.calls[0]?.[1]?.body)).toContain(
        "show_readback",
      );
      expect(await response.text()).not.toContain("fixture-key");
      expect(
        (
          await request({
            operation: crypto.randomUUID(),
            sdp: offer,
            context: { jobId: job.id },
          })
        ).status,
      ).toBe(400);
      const other = await f.createJob();
      expect(
        (
          await f.request(`/api/jobs/${job.id}/customer`, "POST", {
            customerId: other.customer_id,
            version: 1,
          })
        ).status,
      ).toBe(200);
      expect(
        (
          await request({
            operation: crypto.randomUUID(),
            sdp: offer,
            context: {
              jobId: job.id,
              customerId: job.customer_id,
              contextVersion: job.context_version,
            },
          })
        ).status,
      ).toBe(409);
      expect(provider).toHaveBeenCalledTimes(1);
      const crew = createApp({
        db: f.db,
        local: true,
        env: {},
        publicUrl: "http://localhost",
        authenticate: async () => "local-owner",
        voice: fixture(provider).calls,
        principal: {
          businessId: "local-business",
          userId: "local-owner",
          role: "crew",
        },
      });
      const denied = await crew.request("http://localhost/api/voice/sessions", {
        method: "POST",
        headers: {
          Authorization: "Bearer fixture",
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ operation: crypto.randomUUID(), sdp: offer }),
      });
      expect(denied.status).toBe(403);
      expect(provider).toHaveBeenCalledTimes(1);
    } finally {
      await f.close();
    }
  });
});
