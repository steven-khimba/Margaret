import { expect, it, vi } from "vitest";
import { attachVoiceTranscript } from "../apps/api/src/voice-sideband";
import { VoiceTranscript } from "../apps/api/src/voice-learning";
import type { Database } from "../packages/db/src/index";

const db: Database = {
  query: async () => ({ rows: [] }),
  transaction: async (run) => run(db),
};
it("limits only the sideband handshake, keeping transcript capture alive after ten seconds", async () => {
  vi.useFakeTimers();
  // Put native AbortSignal deadlines on the same clock as setTimeout.
  vi.spyOn(AbortSignal, "timeout").mockImplementation((milliseconds) => {
    const controller = new AbortController();
    setTimeout(() => controller.abort(), milliseconds);
    return controller.signal;
  });
  const socket = Object.assign(new EventTarget(), {
    accept: vi.fn(),
    close: vi.fn(),
  });
  let signal: AbortSignal | null | undefined;
  const response = new Response();
  Object.defineProperties(response, {
    status: { value: 101 },
    webSocket: { value: socket },
  });
  vi.stubGlobal(
    "fetch",
    vi.fn<typeof fetch>(async (_input, init) => {
      signal = init?.signal;
      signal?.addEventListener("abort", () =>
        socket.dispatchEvent(new Event("close")),
      );
      return response;
    }),
  );
  const transcript = new VoiceTranscript(db, "business", "owner", "call");
  const receive = vi.spyOn(transcript, "receive").mockResolvedValue();
  const disconnect = vi.spyOn(transcript, "disconnect").mockResolvedValue();
  const changed = vi.fn<() => Promise<void>>().mockResolvedValue();
  try {
    await attachVoiceTranscript(
      "live_fixture",
      "fixture-key",
      transcript,
      changed,
    );
    expect(socket.accept).toHaveBeenCalledOnce();
    await vi.advanceTimersByTimeAsync(30000);
    expect(signal?.aborted).toBe(false);
    expect(disconnect).not.toHaveBeenCalled();
    const event = {
      type: "session.output_transcript.delta",
      event_id: "later",
      delta: "Bye",
      start_ms: 30000,
      end_ms: 31000,
    };
    socket.dispatchEvent(
      new MessageEvent("message", { data: JSON.stringify(event) }),
    );
    socket.dispatchEvent(
      new MessageEvent("message", {
        data: JSON.stringify({ type: "session.closed" }),
      }),
    );
    await vi.advanceTimersByTimeAsync(0);
    expect(receive).toHaveBeenCalledWith(event);
    expect(changed).toHaveBeenCalledOnce();
    expect(socket.close).toHaveBeenCalledOnce();
  } finally {
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
    vi.useRealTimers();
  }
});
it("still aborts a sideband handshake that never completes", async () => {
  vi.useFakeTimers();
  vi.stubGlobal(
    "fetch",
    vi.fn<typeof fetch>(
      async (_input, init) =>
        new Promise<Response>((_resolve, reject) => {
          init?.signal?.addEventListener("abort", () =>
            reject(new Error("Handshake timed out")),
          );
        }),
    ),
  );
  try {
    const attached = attachVoiceTranscript(
      "live_fixture",
      "fixture-key",
      new VoiceTranscript(db, "business", "owner", "call"),
      async () => {},
    );
    const rejected = expect(attached).rejects.toThrow("Handshake timed out");
    await vi.advanceTimersByTimeAsync(10000);
    await rejected;
    expect(vi.getTimerCount()).toBe(0);
  } finally {
    vi.unstubAllGlobals();
    vi.useRealTimers();
  }
});
