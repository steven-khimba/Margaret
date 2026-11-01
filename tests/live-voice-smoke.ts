/** Paid, opt-in provider smoke. Never runs in the regular suite. Uses synthetic audio and an ephemeral DB. */
import { readFile, writeFile, mkdir } from "node:fs/promises";
import { setTimeout as delay } from "node:timers/promises";
import WebSocket from "ws";
import { z } from "zod";
import { voiceSessionConfig } from "../apps/api/src/voice-session-config";
import { createApp } from "../apps/api/src/server";
import { JobInput } from "../packages/domain/src/index";
import { jobRecord } from "../packages/domain/src/contracts";
import { workspace } from "./helpers/workspace";

if (!process.argv.includes("--run")) {
  throw new Error("Requires explicit --run and synthetic PCM audio");
}
const audioPath = process.env.VOICE_TEST_PCM;
const keyFile = process.env.OPENAI_API_KEY_FILE;
if (!audioPath || !keyFile) {
  throw new Error("Set VOICE_TEST_PCM and OPENAI_API_KEY_FILE");
}
const audio = await readFile(audioPath);
const key = (await readFile(keyFile, "utf8")).trim();
const fixture = await workspace();
const app = createApp({
  db: fixture.db,
  local: true,
  env: {},
  publicUrl: "http://localhost",
  authenticate: async () => "local-owner",
});
const events: Record<string, number> = {};
const outputAudio: Buffer[] = [];
let saved: z.infer<typeof jobRecord> | undefined;
let replayed = false;
let busy = false;
let finalUsage: unknown;
let audioTimer: ReturnType<typeof setInterval> | undefined;
let closeTimer: ReturnType<typeof setTimeout> | undefined;
const socket = new WebSocket("wss://api.openai.com/v1/live/sessions", {
  headers: { Authorization: `Bearer ${key}` },
});
const send = (value: unknown) => socket.send(JSON.stringify(value));
const wire = z.object({
  type: z.string(),
  delta: z.string().optional(),
  usage: z.unknown().optional(),
  error: z.object({ message: z.string() }).optional(),
  event: z
    .object({
      type: z.string(),
      item: z
        .object({
          type: z.string(),
          call_id: z.string().optional(),
          name: z.string().optional(),
          arguments: z.string().optional(),
        })
        .optional(),
    })
    .optional(),
});
try {
  await new Promise<void>((resolve, reject) => {
    const timeout = setTimeout(() => {
      socket.terminate();
      reject(new Error("Live smoke timed out"));
    }, 90_000);
    const fail = (error: unknown) => {
      clearTimeout(timeout);
      socket.terminate();
      reject(error);
    };
    socket.on("unexpected-response", (_req, response) => {
      response.resume();
      fail(new Error(`Live HTTP ${response.statusCode}`));
    });
    socket.on("error", fail);
    socket.on("close", () => {
      clearTimeout(timeout);
      if (finalUsage === undefined) {
        reject(new Error("Live closed without final usage"));
      }
    });
    socket.on("open", () =>
      send({
        type: "session.start",
        session: {
          ...voiceSessionConfig(
            "Empty isolated test workspace. No customer records.",
          ),
          audio: {
            format: { type: "audio/pcm", rate: 24000 },
            output: { voice: "willow" },
          },
        },
      }),
    );
    const handle = async (raw: WebSocket.RawData) => {
      const value: unknown = JSON.parse(String(raw));
      const event = wire.parse(value);
      events[event.type] = (events[event.type] ?? 0) + 1;
      if (event.type === "error") {
        throw new Error(event.error?.message ?? "Live provider error");
      }
      if (event.type === "session.started") {
        console.error("Live session started; streaming synthetic speech");
        let offset = -9600; // 200 ms leading silence, then the actual recording.
        audioTimer = setInterval(() => {
          const chunk =
            offset < 0 || offset >= audio.length
              ? Buffer.alloc(1920)
              : audio.subarray(offset, offset + 1920);
          offset += 1920;
          if (socket.readyState === WebSocket.OPEN) {
            send({
              type: "session.input_audio.append",
              audio: chunk.toString("base64"),
            });
          }
        }, 40);
      }
      if (event.type === "session.output_audio.delta" && event.delta) {
        outputAudio.push(Buffer.from(event.delta, "base64"));
      }
      const item = event.event?.item;
      if (
        event.type === "response.event" &&
        event.event?.type === "response.output_item.done" &&
        item?.type === "function_call"
      ) {
        if (busy || saved) {
          throw new Error("Unexpected additional job tool call");
        }
        busy = true;
        if (item.name !== "prepare_job" || !item.call_id || !item.arguments) {
          throw new Error("Unexpected tool");
        }
        const value: unknown = JSON.parse(item.arguments);
        const job = JobInput.strict().parse(value);
        if (
          job.customer.toLowerCase() !== "test customer" ||
          !job.title.toLowerCase().includes("gate") ||
          !job.site.toLowerCase().includes("test cottage")
        ) {
          throw new Error("Spoken sample details were not preserved");
        }
        const body = { operation: crypto.randomUUID(), confirmed: true, job };
        const request = () =>
          app.request("http://localhost/api/voice/jobs", {
            method: "POST",
            headers: {
              Authorization: "Bearer sample-test",
              "Content-Type": "application/json",
            },
            body: JSON.stringify(body),
          });
        // The explicit test approval stands in for the app's Save job tap; real UI always asks.
        const response = await request();
        if (response.status !== 201) {
          throw new Error("Confirmed job save failed: " + response.status);
        }
        saved = jobRecord.parse(await response.json());
        const replay = await request();
        replayed =
          replay.status === 201 &&
          jobRecord.parse(await replay.json()).id === saved.id;
        send({
          type: "response.item.create",
          item: {
            type: "function_call_output",
            call_id: item.call_id,
            output: JSON.stringify({ status: "saved", job_id: saved.id }),
          },
        });
        send({ type: "response.create" });
        console.error(
          "Spoken request produced a persisted sample job; retry returned the same record",
        );
        closeTimer = setTimeout(() => send({ type: "session.close" }), 8000);
      }
      if (event.type === "session.closed") {
        finalUsage = event.usage;
        clearTimeout(timeout);
        socket.close();
        resolve();
      }
    };
    socket.on("message", (raw) => {
      handle(raw).catch(fail);
    });
  });
  if (!saved || !replayed || outputAudio.length === 0) {
    throw new Error("Incomplete audio/tool/save evidence");
  }
  const rows = (
    await fixture.db.query("SELECT id,business_id FROM jobs ORDER BY id")
  ).rows;
  if (rows.length !== 1 || rows[0]?.business_id !== "local-business") {
    throw new Error("Unexpected job count or tenant");
  }
  await mkdir("artifacts/voice", { recursive: true });
  const result = {
    testedAt: new Date().toISOString(),
    provider: "OpenAI GPT-Live + Responses",
    input: "Synthetic spoken audio, PCM16 mono 24kHz",
    audioSeconds: audio.length / 48000,
    outputAudioBytes: Buffer.concat(outputAudio).length,
    job: saved,
    jobsSaved: rows.length,
    idempotentReplay: replayed,
    otherBusinessJobs: rows.filter(
      (row) => row.business_id !== "local-business",
    ).length,
    usage: finalUsage,
    events,
    scope:
      "Real provider WebSocket audio and production confirmed-save handler; isolated in-memory PostgreSQL. Save confirmation simulated under explicit test approval. Not an iPhone microphone/WebRTC test.",
  };
  await writeFile(
    "artifacts/voice/live-job-test.json",
    JSON.stringify(result, null, 2) + "\n",
  );
  await writeFile(".data/voice-test-reply.pcm", Buffer.concat(outputAudio));
  console.error(JSON.stringify(result, null, 2));
} finally {
  clearInterval(audioTimer);
  clearTimeout(closeTimer);
  socket.terminate();
  await delay(50);
  await fixture.close();
}
