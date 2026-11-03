import { describe, expect, it, vi } from "vitest";
import { VoiceCalls } from "../apps/api/src/voice-calls";
import { voiceWelcome } from "../apps/api/src/voice-welcome";
import { voiceSessionConfig } from "../apps/api/src/voice-session-config";
import { readFile } from "node:fs/promises";

describe("Margaret's warm call opening", () => {
  it("keeps the native startup regression fixture aligned with all current capabilities", async () => {
    const raw = await readFile(
      "apps/ios/Tests/Fixtures/voice-session-started.json",
      "utf8",
    );
    const fixture: unknown = JSON.parse(raw);
    expect(Buffer.byteLength(raw)).toBeGreaterThan(16_384);
    vi.useFakeTimers();
    vi.setSystemTime(new Date("2026-11-02T11:59:00Z"));
    try {
      expect(fixture).toEqual({
        type: "session.started",
        event_id: "fixture-startup",
        session: {
          id: "live_fixture",
          ...voiceSessionConfig(
            "",
            undefined,
            true,
            true,
            true,
            true,
            voiceWelcome(Date.parse("2026-11-02T11:59:00Z")),
            true,
            true,
            true,
            true,
            true,
            true,
            true,
            true,
            true,
          ),
        },
      });
    } finally {
      vi.useRealTimers();
    }
  });
  it("uses Irish local time including daylight saving and keeps the overnight greeting natural", () => {
    for (const [instant, wording] of [
      ["2026-11-02T04:59:00Z", "Hey, how are you getting on?"],
      ["2026-11-02T05:00:00Z", "Hey, how's your morning going?"],
      ["2026-11-02T11:59:00Z", "Hey, how's your morning going?"],
      ["2026-07-02T11:30:00Z", "Hey, how's your afternoon going?"],
      ["2026-11-02T18:00:00Z", "Hey, how's your evening going?"],
      ["2026-11-02T23:00:00Z", "Hey, how are you getting on?"],
    ]) {
      expect(voiceWelcome(Date.parse(instant ?? ""))).toContain(wording);
    }
  });
  it("seeds the spoken opening at startup, permits the once-only nudge and retains the opening across retries", async () => {
    let stored: unknown;
    let now = Date.parse("2026-11-02T11:59:00Z");
    const provider = vi.fn<typeof fetch>(async () =>
      Response.json({
        session: { id: "live_welcome" },
        transport: {
          type: "webrtc",
          sdp: "v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n",
        },
      }),
    );
    const calls = new VoiceCalls(
      {
        read: async () => structuredClone(stored),
        write: async (state) => {
          stored = structuredClone(state);
        },
        schedule: async () => {},
      },
      { key: "fixture-key", enabled: "true", now: () => now, fetch: provider },
    );
    const operation = crypto.randomUUID();
    const offer = "v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n";
    const answer = await calls.create(
      "owner",
      operation,
      offer,
      "customer data is not greeting authority",
    );
    expect(answer.welcome).toContain("Hey, how's your morning going?");
    const body: unknown = JSON.parse(String(provider.mock.calls[0]?.[1]?.body));
    expect(body).toMatchObject({
      session: {
        input: [
          {
            type: "message",
            role: "developer",
            content: [{ type: "input_text", text: answer.welcome }],
          },
        ],
        client: {
          data_channel: {
            allowed_client_events: expect.arrayContaining([
              "session.commentary.append",
            ]),
          },
        },
      },
    });
    expect(answer.welcome).not.toContain("customer data");
    expect(answer.welcome).toContain(
      "If you have already greeted them, do not greet again",
    );
    expect(answer.welcome).toContain("If the caller speaks first, listen");
    now += 120_000;
    expect(
      await calls.create("owner", operation, offer, "different data"),
    ).toEqual(answer);
    expect(provider).toHaveBeenCalledTimes(1);
  });
});
