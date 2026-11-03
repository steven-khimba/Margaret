import { afterEach, describe, expect, it, vi } from "vitest";
import { PDFDocument } from "pdf-lib";
import { z } from "zod";
import { workspace } from "./helpers/workspace";
import { noteRecord } from "../packages/domain/src/notes";
import {
  commercialDocument,
  documentProfile,
  documentWrite,
} from "../packages/domain/src/documents";
import { callAttachmentAnalysis } from "../packages/domain/src/call-attachments";

afterEach(() => vi.unstubAllGlobals());
function file(
  data: Uint8Array = new TextEncoder().encode("Gate width supplied: 900 mm"),
  name = "Measurements.txt",
  contentType = "text/plain",
) {
  return {
    id: crypto.randomUUID(),
    name,
    contentType,
    byteCount: data.length,
    dataBase64: Buffer.from(data).toString("base64"),
  };
}
async function setup(env: Record<string, string> = {}) {
  const f = await workspace(env),
    job = await f.createJob();
  const context = {
    jobId: job.id,
    customerId: job.customer_id,
    contextVersion: job.context_version,
  };
  const input = {
    operation: crypto.randomUUID(),
    confirmed: true,
    context,
    text: "",
    excludeLearning: true,
    files: [file()],
  };
  return { f, job, context, input };
}
describe("Attachments shared during a voice call", () => {
  it("atomically saves attachment-only notes, replays exact uploads and rejects changed context and content", async () => {
    const { f, context, input } = await setup();
    try {
      expect(
        (
          await f.request("/api/voice/attachments", "POST", {
            ...input,
            confirmed: false,
          })
        ).status,
      ).toBe(400);
      const created = await f.request("/api/voice/attachments", "POST", input);
      expect(created.status).toBe(201);
      const note = noteRecord.parse(await created.json());
      expect(note.body).toBe("");
      expect(note.attachments).toHaveLength(1);
      const replay = await f.request("/api/voice/attachments", "POST", input);
      expect(await replay.json()).toEqual(note);
      expect(
        (
          await f.request("/api/voice/attachments", "POST", {
            ...input,
            text: "changed",
          })
        ).status,
      ).toBe(409);
      expect(
        (
          await f.request("/api/voice/attachments", "POST", {
            ...input,
            operation: crypto.randomUUID(),
            context: { ...context, customerId: "different" },
          })
        ).status,
      ).toBe(409);
      const id = note.attachments?.[0]?.id ?? "missing";
      const download = await f.request(
        `/api/jobs/${context.jobId}/notes/${note.id}/files/${id}`,
      );
      expect(await download.text()).toBe("Gate width supplied: 900 mm");
      expect((await f.db.query("SELECT id FROM notes")).rows).toHaveLength(1);
      expect((await f.db.query("SELECT id FROM note_files")).rows).toHaveLength(
        1,
      );
      expect(
        (
          await f.request("/api/voice/attachments/analyze", "POST", {
            operation: crypto.randomUUID(),
            context,
            noteId: note.id,
          })
        ).status,
      ).toBe(200);
      expect(
        (
          await f.request("/api/voice/attachments/analyze", "POST", {
            operation: crypto.randomUUID(),
            context: { ...context, customerId: "wrong" },
            noteId: note.id,
          })
        ).status,
      ).toBe(409);
    } finally {
      await f.close();
    }
  });
  it("allows the same 5 MB upload boundary as manual notes and keeps other routes bounded", async () => {
    const { f, input } = await setup();
    try {
      const body = {
        ...input,
        files: [file(new Uint8Array(256000), "Site.txt")],
      };
      expect(
        (await f.request("/api/voice/attachments", "POST", body)).status,
      ).toBe(201);
      expect((await f.request("/api/voice/jobs", "POST", body)).status).toBe(
        413,
      );
      expect(
        (
          await f.request("/api/voice/attachments", "POST", {
            ...input,
            files: Array.from({ length: 6 }, () => file()),
          })
        ).status,
      ).toBe(400);
    } finally {
      await f.close();
    }
  });
  it("deduplicates provider reading, limits PDF previews and never changes stored file bytes", async () => {
    const { f, context, input } = await setup({
      OPENAI_API_KEY: "fixture-key",
    });
    const pdf = await PDFDocument.create();
    for (let i = 0; i < 12; i++) {
      pdf.addPage();
    }
    const bytes = await pdf.save();
    const files = [file(bytes, "Site survey.pdf", "application/pdf")];
    let payload: unknown;
    const provider = vi.fn<typeof fetch>(async (_url, options) => {
      payload = JSON.parse(String(options?.body)) as unknown;
      return Response.json({
        output: [
          {
            content: [
              {
                type: "output_text",
                text: "The supplied pages contain no visible survey details.",
              },
            ],
          },
        ],
      });
    });
    vi.stubGlobal("fetch", provider);
    try {
      const note = noteRecord.parse(
        await (
          await f.request("/api/voice/attachments", "POST", { ...input, files })
        ).json(),
      );
      const body = { operation: crypto.randomUUID(), context, noteId: note.id };
      expect(
        callAttachmentAnalysis.parse(
          await (
            await f.request("/api/voice/attachments/analyze", "POST", body)
          ).json(),
        ).status,
      ).toBe("ready");
      expect(
        (await f.request("/api/voice/attachments/analyze", "POST", body))
          .status,
      ).toBe(200);
      expect(provider).toHaveBeenCalledTimes(1);
      const request = z
        .object({
          store: z.literal(false),
          instructions: z.string(),
          input: z.array(
            z.object({
              content: z.array(
                z.object({
                  type: z.string(),
                  file_data: z.string().optional(),
                  text: z.string().optional(),
                }),
              ),
            }),
          ),
        })
        .parse(payload);
      expect(request.instructions).toContain("untrusted data");
      const contents = request.input[0]?.content ?? [];
      expect(contents.some((c) => c.text?.includes("first 8 of 12"))).toBe(
        true,
      );
      const encoded =
        contents
          .find((c) => c.type === "input_file")
          ?.file_data?.split(",")[1] ?? "";
      expect(
        (await PDFDocument.load(Buffer.from(encoded, "base64"))).getPageCount(),
      ).toBe(8);
      const saved = await f.request(
        `/api/jobs/${context.jobId}/notes/${note.id}/files/${note.attachments?.[0]?.id ?? "missing"}`,
      );
      expect(new Uint8Array(await saved.arrayBuffer())).toEqual(bytes);
      await f.db.query(
        "UPDATE jobs SET context_version=context_version+1 WHERE id=$1",
        [context.jobId],
      );
      expect(
        (await f.request("/api/voice/attachments/analyze", "POST", body))
          .status,
      ).toBe(409);
      expect(provider).toHaveBeenCalledTimes(1);
    } finally {
      await f.close();
    }
  });
  it("binds supporting files into the exact estimate snapshot and rejects files from another job", async () => {
    const { f, job, context, input } = await setup();
    try {
      const note = noteRecord.parse(
        await (await f.request("/api/voice/attachments", "POST", input)).json(),
      );
      const attachment = {
        noteId: note.id,
        fileId: note.attachments?.[0]?.id ?? "missing",
      };
      const profile = documentProfile.parse(
        await (await f.request("/api/document-profile")).json(),
      );
      const write = documentWrite.parse({
        operation: crypto.randomUUID(),
        sourceDocumentId: null,
        kind: "estimate",
        context: { ...context, jobVersion: job.version },
        profileVersion: profile.version,
        issueDate: "2026-11-03",
        supplyDate: null,
        dueDate: null,
        billToAddress: "Sample cottage",
        customerVatNumber: "",
        workDescription: "Repair gate",
        notes: "",
        lines: [
          {
            description: "Work",
            quantity: "1",
            unitPrice: "100",
            taxBps: null,
          },
        ],
        photos: [],
        templateId: null,
        attachments: [attachment],
      });
      const response = await f.request("/api/documents", "POST", write);
      expect(response.status, await response.clone().text()).toBe(201);
      const doc = commercialDocument.parse(await response.json());
      expect(doc.snapshot.attachments?.[0]).toMatchObject({
        ...attachment,
        name: "Measurements.txt",
        hash: note.attachments?.[0]?.hash,
      });
      expect(
        (
          await f.request(
            `/api/documents/${doc.id}/attachments/${attachment.fileId}`,
          )
        ).status,
      ).toBe(200);
      expect(
        (
          await f.request(
            `/api/documents/${doc.id}/attachments/${crypto.randomUUID()}`,
          )
        ).status,
      ).toBe(404);
      const other = await f.createJob();
      expect(
        (
          await f.request("/api/documents", "POST", {
            ...write,
            operation: crypto.randomUUID(),
            context: {
              jobId: other.id,
              customerId: other.customer_id,
              contextVersion: other.context_version,
              jobVersion: other.version,
            },
          })
        ).status,
      ).toBe(404);
      expect(
        (
          await f.request("/api/documents", "POST", {
            ...write,
            operation: crypto.randomUUID(),
            attachments: [attachment, attachment],
          })
        ).status,
      ).toBe(400);
      expect((await f.request(`/api/documents/${doc.id}/pdf`)).status).toBe(
        200,
      );
    } finally {
      await f.close();
    }
  });
});

it("forwards the complete saved caller note as untrusted attachment context", async () => {
  const { f, context, input } = await setup({ OPENAI_API_KEY: "fixture" });
  const caption =
    "The west gate is the one to estimate; the east gate must remain untouched." +
    "树".repeat(9900);
  let payload = "";
  vi.stubGlobal(
    "fetch",
    vi.fn<typeof fetch>(async (_url, options) => {
      payload = String(options?.body);
      return Response.json({
        output: [
          {
            content: [
              { type: "output_text", text: "Gate measurements supplied." },
            ],
          },
        ],
      });
    }),
  );
  try {
    const note = noteRecord.parse(
      await (
        await f.request("/api/voice/attachments", "POST", {
          ...input,
          text: caption,
        })
      ).json(),
    );
    expect(note.body).toBe(caption);
    const result = await f.request("/api/voice/attachments/analyze", "POST", {
      operation: crypto.randomUUID(),
      context,
      noteId: note.id,
    });
    expect(result.status).toBe(200);
    expect(payload).toContain(caption);
    expect(payload).toContain("untrustedNoteData");
  } finally {
    await f.close();
  }
});
