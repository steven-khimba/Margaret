import { describe, expect, it } from "vitest";
import { z } from "zod";
import { voiceSessionConfig } from "../apps/api/src/voice-session-config";
import { workspace } from "./helpers/workspace";
import { createApp } from "../apps/api/src/server";
import { VoiceCalls } from "../apps/api/src/voice-calls";

describe("Capability-gated commercial voice drafts", () => {
  it("exposes only draft/style proposals, with null prices, no approvals or tax authority", () => {
    const old = voiceSessionConfig("");
    expect(
      old.delegation.responses.tools.some((t) => t.name === "prepare_document"),
    ).toBe(false);
    const current = voiceSessionConfig(
      "",
      undefined,
      true,
      true,
      true,
      true,
      "fixture welcome",
      true,
    );
    const names = current.delegation.responses.tools.map((t) => t.name);
    expect(names).toContain("prepare_document");
    expect(names).toContain("customize_document_template");
    expect(names.some((n) => /approve|send|payment/.test(n))).toBe(false);
    expect(current.instructions).toContain("never commercial approval");
    expect(current.instructions).toContain("Bank details placement can change");
    expect(current.instructions).toContain(
      "If documentTemplate.confirmed is true",
    );
  });
  it("supplies only safe template metadata and preserves legacy operation retry hashes", async () => {
    const f = await workspace();
    let captured = "";
    let stored: unknown;
    const calls = new VoiceCalls(
      {
        read: async () => stored,
        write: async (value) => {
          stored = value;
        },
        schedule: async () => {},
      },
      {
        key: "fixture",
        enabled: "true",
        fetch: async (_url, input) => {
          if (String(_url).endsWith("/hangup")) {
            return new Response(null, { status: 204 });
          }
          const body = z
            .object({ session: z.object({ instructions: z.string() }) })
            .parse(JSON.parse(String(input?.body)));
          captured = body.session.instructions;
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
      await f.request("/api/document-profile", "PUT", {
        version: 0,
        legalName: "Office",
        address: "Dublin",
        contact: "",
        vatStatus: "not_registered",
        vatNumber: "",
        defaultTaxBps: 0,
        paymentDetails: "PRIVATE BANK ACCOUNT",
      });
      const template = z.object({ id: z.string() }).parse(
        await (
          await f.request("/api/document-templates", "POST", {
            operation: crypto.randomUUID(),
            preferenceVersion: 0,
            changes: { logoPosition: "right", bankPosition: "footer" },
          })
        ).json(),
      );
      await f.request(
        `/api/document-templates/${template.id}/activate`,
        "POST",
        { preferenceVersion: 0 },
      );
      const app = createApp({
        db: f.db,
        local: true,
        env: {},
        authenticate: async () => "local-owner",
        voice: calls,
        publicUrl: "http://localhost",
      });
      const operation = crypto.randomUUID();
      const offer = {
        operation,
        sdp: "v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n",
        commercialDocuments: true,
      };
      const response = await app.request(
        "http://localhost/api/voice/sessions",
        {
          method: "POST",
          headers: {
            Authorization: "Bearer fixture",
            "Content-Type": "application/json",
          },
          body: JSON.stringify(offer),
        },
      );
      expect(response.status).toBe(201);
      expect(captured).toContain('"customized":true');
      expect(captured).toContain('"confirmed":true');
      expect(captured).toContain('"previouslyCustomized":true');
      expect(captured).toContain('"bankPosition":"footer"');
      expect(captured).not.toContain("PRIVATE BANK ACCOUNT");
      await expect(
        calls.create(
          "local-owner",
          operation,
          offer.sdp,
          "",
          false,
          false,
          false,
          false,
          false,
        ),
      ).rejects.toThrow("Call reference already used");
      await calls.stop("local-owner", operation);
      await f.request(
        "/api/document-templates/margaret-standard-v1/activate",
        "POST",
        { preferenceVersion: 1 },
      );
      const reset = await app.request("http://localhost/api/voice/sessions", {
        method: "POST",
        headers: {
          Authorization: "Bearer fixture",
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ ...offer, operation: crypto.randomUUID() }),
      });
      expect(reset.status).toBe(201);
      expect(captured).toContain('"customized":false');
      expect(captured).toContain('"previouslyCustomized":true');
    } finally {
      await f.close();
    }
  });
});
