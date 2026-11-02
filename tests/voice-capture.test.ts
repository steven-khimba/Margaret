import { describe, expect, it, vi } from "vitest";
import { VoiceCalls } from "../apps/api/src/voice-calls";
import { voiceSessionConfig } from "../apps/api/src/voice-session-config";
import {
  irishCounties,
  dublinPostalDistricts,
} from "../packages/domain/src/irish-address-presets";

describe("Call-local code read-back capability", () => {
  it("keeps old clients unchanged and enables only the required transcript and instruction events", async () => {
    const provider = vi.fn<typeof fetch>(async () =>
      Response.json({
        session: { id: "live_capture" },
        transport: {
          type: "webrtc",
          sdp: "v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n",
        },
      }),
    );
    let stored: unknown;
    const calls = new VoiceCalls(
      {
        read: async () => structuredClone(stored),
        write: async (value) => {
          stored = structuredClone(value);
        },
        schedule: async () => {},
      },
      { key: "fixture-key", enabled: "true", fetch: provider },
    );
    const operation = crypto.randomUUID();
    const offer = "v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n";
    const answer = await calls.create(
      "owner",
      operation,
      offer,
      "",
      true,
      true,
      true,
      true,
    );
    expect(JSON.stringify(answer)).not.toContain("fixture-key");
    const body: unknown = JSON.parse(String(provider.mock.calls[0]?.[1]?.body));
    expect(body).toMatchObject({
      session: {
        client: {
          data_channel: {
            allowed_client_events: [
              "session.close",
              "session.commentary.append",
              "response.item.create",
              "response.create",
              "session.instructions.append",
            ],
            allowed_server_events: expect.arrayContaining([
              { type: "session.input_transcript.delta" },
              { type: "session.instructions.appended" },
            ]),
          },
        },
      },
    });
    await expect(
      calls.create("owner", operation, offer, "", true, true, true, false),
    ).rejects.toThrow("reference already used");
    expect(provider).toHaveBeenCalledTimes(1);
    expect(
      voiceSessionConfig("").delegation.responses.tools.map(
        (tool) => tool.name,
      ),
    ).not.toContain("begin_code_capture");
  });
  it("keeps confirmation read-only, requires the exact capture token, and supplies bounded Irish vocabulary", () => {
    const config = voiceSessionConfig("", undefined, true, true, true, true);
    const tools = config.delegation.responses.tools;
    expect(tools.find((tool) => tool.name === "show_readback")).toMatchObject({
      strict: true,
      parameters: {
        additionalProperties: false,
        required: [
          "customer",
          "kind",
          "value",
          "confirmation_required",
          "capture_id",
        ],
      },
    });
    expect(config.instructions).toContain(
      "Never interpret a spoken yes as the button confirmation",
    );
    expect(config.delegation.responses.instructions).toContain(
      "never saves a record",
    );
    expect(config.instructions).toContain("start a separate call");
    expect(new Set(irishCounties).size).toBe(32);
    expect(new Set(dublinPostalDistricts).size).toBe(22);
    expect(dublinPostalDistricts).toContain("D6W");
    expect(dublinPostalDistricts).not.toContain("D19");
  });
});
