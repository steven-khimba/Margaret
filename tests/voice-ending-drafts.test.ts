import { describe, expect, it } from "vitest";
import { voiceSessionConfig } from "../apps/api/src/voice-session-config";
import { VoiceCalls } from "../apps/api/src/voice-calls";
import { createApp } from "../apps/api/src/server";
import { workspace } from "./helpers/workspace";
import { z } from "zod";

describe("Native call ending and automatic document drafts", () => {
  it("offers the tools only to capable apps and separates drafts from approval", () => {
    const legacy = voiceSessionConfig("");
    expect(
      legacy.delegation.responses.tools.some(
        (tool) => tool.name === "end_call",
      ),
    ).toBe(false);
    const current = voiceSessionConfig(
      "",
      undefined,
      true,
      true,
      true,
      true,
      "Welcome",
      true,
      true,
      true,
    );
    expect(
      current.delegation.responses.tools.map((tool) => tool.name),
    ).toContain("end_call");
    expect(current.instructions).toContain(
      "save the complete draft automatically",
    );
    expect(current.instructions).toContain("delegate to end_call immediately");
    expect(current.delegation.responses.instructions).toContain(
      "Quoted or background speech",
    );
    expect(
      current.delegation.responses.tools.some((tool) =>
        /approve|send|payment/.test(tool.name),
      ),
    ).toBe(false);
  });
  it("passes capabilities through the authenticated route and binds retries to them", async () => {
    const f = await workspace();
    let stored: unknown;
    let configured: unknown;
    const calls = new VoiceCalls(
      {
        read: async () => stored,
        write: async (value) => {
          stored = value;
        },
        schedule: async () => {},
      },
      {
        enabled: "true",
        key: "fixture",
        fetch: async (_url, options) => {
          configured = JSON.parse(String(options?.body)) as unknown;
          return Response.json({
            session: { id: "live_fixture" },
            transport: {
              type: "webrtc",
              sdp: "v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n",
            },
          });
        },
      },
    );
    try {
      const app = createApp({
        db: f.db,
        local: true,
        env: {},
        authenticate: async () => "local-owner",
        voice: calls,
        publicUrl: "http://localhost",
      });
      const input = {
        operation: crypto.randomUUID(),
        sdp: "v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n",
        endCall: true,
        commercialDocuments: true,
        automaticDocumentDrafts: true,
        spokenReview: true,
        draftRevision: true,
        callReliability: true,
        jobContinuity: true,
      };
      const request = (body: typeof input) =>
        app.request("http://localhost/api/voice/sessions", {
          method: "POST",
          headers: {
            Authorization: "Bearer fixture",
            "Content-Type": "application/json",
          },
          body: JSON.stringify(body),
        });
      expect((await request(input)).status).toBe(201);
      const config = z
        .object({
          session: z.object({
            instructions: z.string(),
            delegation: z.object({
              responses: z.object({
                tools: z.array(z.object({ name: z.string() })),
              }),
            }),
          }),
        })
        .parse(configured);
      expect(config.session.instructions).toContain(
        "save the complete draft automatically",
      );
      expect(
        config.session.delegation.responses.tools.map((tool) => tool.name),
      ).toContain("end_call");
      expect(
        config.session.delegation.responses.tools.map((tool) => tool.name),
      ).toContain("finish_pdf_review");
      expect(
        config.session.delegation.responses.tools.map((t) => t.name),
      ).toContain("revise_draft_line");
      expect((await request({ ...input, draftRevision: false })).status).toBe(
        409,
      );
      expect((await request({ ...input, spokenReview: false })).status).toBe(
        409,
      );
      expect((await request({ ...input, callReliability: false })).status).toBe(
        409,
      );
      expect((await request(input)).status).toBe(201);
      expect((await request({ ...input, endCall: false })).status).toBe(409);
      expect(
        (await request({ ...input, automaticDocumentDrafts: false })).status,
      ).toBe(409);
    } finally {
      await f.close();
    }
  });
});
