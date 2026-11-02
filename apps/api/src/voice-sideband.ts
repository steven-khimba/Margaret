import { z } from "zod";
import type { VoiceTranscript } from "./voice-learning";
interface Sideband {
  accept(): void;
  close(): void;
  addEventListener(
    type: "message",
    callback: (event: { data: unknown }) => void,
  ): void;
  addEventListener(type: "close" | "error", callback: () => void): void;
}
const socketSchema = z.custom<Sideband>(
  (value: unknown) =>
    typeof value === "object" &&
    value !== null &&
    "accept" in value &&
    typeof value.accept === "function" &&
    "close" in value &&
    typeof value.close === "function" &&
    "addEventListener" in value &&
    typeof value.addEventListener === "function",
);
export async function attachVoiceTranscript(
  providerId: string,
  key: string,
  transcript: VoiceTranscript,
  changed: () => Promise<void>,
) {
  const deadline = new AbortController();
  const timeout = setTimeout(() => deadline.abort(), 10000);
  let response: Response;
  try {
    response = await fetch(
      "https://api.openai.com/v1/live/sessions/" +
        encodeURIComponent(providerId) +
        "/attach",
      {
        headers: { Authorization: "Bearer " + key, Upgrade: "websocket" },
        signal: deadline.signal,
      },
    );
  } finally {
    // The deadline covers the handshake only. Aborting an upgraded fetch also
    // closes its WebSocket, losing the rest of the call and finalisation event.
    clearTimeout(timeout);
  }
  if (response.status !== 101 || !("webSocket" in response)) {
    throw new Error("Voice transcript attachment unavailable");
  }
  const socket = socketSchema.parse(response.webSocket);
  let broken = false;
  socket.addEventListener("message", (event) => {
    if (broken) {
      return;
    }
    if (typeof event.data !== "string" || event.data.length > 200000) {
      broken = true;
      socket.close();
      return;
    }
    let value: unknown;
    try {
      value = JSON.parse(event.data) as unknown;
    } catch {
      broken = true;
      socket.close();
      return;
    }
    // Reflected audio is never persisted or forwarded to learning.
    const type = z.object({ type: z.string() }).safeParse(value).data?.type;
    if (!type?.includes("transcript") && type !== "session.closed") {
      return;
    }
    transcript
      .receive(value)
      .then(async () => {
        if (type === "session.closed") {
          await changed();
          socket.close();
        }
      })
      .catch(() => {
        broken = true;
        socket.close();
      });
  });
  const disconnect = () => {
    transcript.disconnect().catch(() => {});
  };
  socket.addEventListener("close", disconnect);
  socket.addEventListener("error", disconnect);
  socket.accept();
}
