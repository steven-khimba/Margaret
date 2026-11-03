import { afterAll, beforeAll, expect, test } from "vitest";
import { z } from "zod";
import { workspace } from "./helpers/workspace";
import { noteRecord } from "../packages/domain/src/notes";
import { jobDetail } from "../packages/domain/src/contracts";
import { createApp } from "../apps/api/src/server";
import { bytesBase64 } from "../apps/api/src/document-records";

let w: Awaited<ReturnType<typeof workspace>>;
beforeAll(async () => {
  w = await workspace();
});
afterAll(async () => {
  await w.close();
});
function file(
  data: Uint8Array = new TextEncoder().encode("Gate measurements: 90 cm"),
) {
  return {
    id: crypto.randomUUID(),
    name: "Gate measurements.txt",
    contentType: "text/plain",
    byteCount: data.length,
    dataBase64: bytesBase64(data),
  };
}
async function save(
  attachments = [file()],
  text = "",
  operation = crypto.randomUUID(),
) {
  const job = await w.createJob();
  const input = {
    customerId: job.customer_id,
    contextVersion: job.context_version,
    text,
    attachments,
  };
  const response = await w.request(`/api/jobs/${job.id}/notes`, "POST", input, {
    "Idempotency-Key": operation,
  });
  return { job, input, response, operation };
}

test("attachment-only notes commit, list, download and replay exact bytes across chunks", async () => {
  const bytes = new Uint8Array(700_000).map((_, index) => index % 251);
  const saved = await save([file(bytes)]);
  expect(saved.response.status).toBe(201);
  const note = noteRecord.parse(await saved.response.json());
  expect(note.body).toBe("");
  const attached = note.attachments?.[0];
  expect(attached).toBeDefined();
  const replay = await w.request(
    `/api/jobs/${saved.job.id}/notes`,
    "POST",
    saved.input,
    { "Idempotency-Key": saved.operation },
  );
  expect(await replay.json()).toEqual(note);
  const detail = jobDetail.parse(
    await (await w.request(`/api/jobs/${saved.job.id}`)).json(),
  );
  expect(detail.notes[0]?.attachments).toEqual(note.attachments);
  expect(JSON.stringify(detail)).not.toContain("dataBase64");
  const download = await w.request(
    `/api/jobs/${saved.job.id}/notes/${note.id}/files/${attached?.id}`,
  );
  expect(download.status).toBe(200);
  expect(download.headers.get("content-type")).toBe("application/octet-stream");
  expect(download.headers.get("cache-control")).toBe("no-store");
  expect(download.headers.get("x-content-type-options")).toBe("nosniff");
  expect(download.headers.get("content-disposition")).toContain("attachment;");
  expect(new Uint8Array(await download.arrayBuffer())).toEqual(bytes);
  expect(
    (await w.db.query("SELECT id FROM notes WHERE job_id=$1", [saved.job.id]))
      .rows,
  ).toHaveLength(1);
  expect(
    (
      await w.db.query(
        "SELECT position FROM note_file_chunks WHERE file_id=$1",
        [attached?.id],
      )
    ).rows,
  ).toHaveLength(2);
  await w.db.query(
    "UPDATE jobs SET archived_at='2026-11-03T00:00:00Z' WHERE id=$1",
    [saved.job.id],
  );
  expect(
    (
      await w.request(
        `/api/jobs/${saved.job.id}/notes/${note.id}/files/${attached?.id}`,
      )
    ).status,
  ).toBe(200);
});

test("bad file bytes roll back the note and earlier file chunks, and key reuse cannot change content", async () => {
  const job = await w.createJob();
  const good = file();
  const bad = { ...file(), byteCount: 99 };
  const before = (await w.db.query("SELECT id FROM note_files")).rows.length;
  const chunksBefore = (
    await w.db.query("SELECT file_id FROM note_file_chunks")
  ).rows.length;
  const response = await w.request(`/api/jobs/${job.id}/notes`, "POST", {
    customerId: job.customer_id,
    contextVersion: job.context_version,
    text: "",
    attachments: [good, bad],
  });
  expect(response.status).toBe(400);
  expect(
    (await w.db.query("SELECT id FROM notes WHERE job_id=$1", [job.id])).rows,
  ).toHaveLength(0);
  expect(
    (await w.db.query("SELECT id FROM note_files WHERE id=$1", [good.id])).rows,
  ).toHaveLength(0);
  expect(
    (
      await w.db.query(
        "SELECT file_id FROM note_file_chunks WHERE file_id=$1",
        [good.id],
      )
    ).rows,
  ).toHaveLength(0);
  expect((await w.db.query("SELECT id FROM note_files")).rows).toHaveLength(
    before,
  );
  expect(
    (await w.db.query("SELECT file_id FROM note_file_chunks")).rows,
  ).toHaveLength(chunksBefore);
  const saved = await save();
  expect(saved.response.status).toBe(201);
  expect(
    (
      await w.request(
        `/api/jobs/${saved.job.id}/notes`,
        "POST",
        { ...saved.input, text: "Changed" },
        { "Idempotency-Key": saved.operation },
      )
    ).status,
  ).toBe(409);
});

test("empty, oversized, unsafe-name and noncanonical inputs are rejected without a note", async () => {
  const job = await w.createJob();
  for (const attachments of [
    [],
    [{ ...file(), name: "../private.pdf" }],
    [{ ...file(), name: "\ud800.pdf" }],
    [{ ...file(), byteCount: 3, dataBase64: "AAAAA" }],
    [{ ...file(), name: "unsafe\r\nheader" }],
    [{ ...file(), byteCount: 1, dataBase64: "ZE==" }],
    Array.from({ length: 6 }, () => file()),
    [{ ...file(), byteCount: 5 * 1024 * 1024 + 1 }],
  ]) {
    expect(
      (
        await w.request(`/api/jobs/${job.id}/notes`, "POST", {
          customerId: job.customer_id,
          contextVersion: job.context_version,
          text: "",
          attachments,
        })
      ).status,
    ).toBe(400);
  }
  expect(
    (await w.db.query("SELECT id FROM notes WHERE job_id=$1", [job.id])).rows,
  ).toHaveLength(0);
});

test("downloads enforce exact job, customer context, business and assigned crew", async () => {
  const saved = await save();
  const note = noteRecord.parse(await saved.response.json());
  const attachment = z.string().parse(note.attachments?.[0]?.id);
  const path = `/api/jobs/${saved.job.id}/notes/${note.id}/files/${attachment}`;
  const otherJob = await w.createJob();
  expect(
    (await w.request(path.replace(saved.job.id, otherJob.id))).status,
  ).toBe(404);
  await w.db.query(
    "INSERT INTO memberships VALUES('other-business','local-owner','owner'),('local-business','file-crew','crew')",
  );
  expect(
    (
      await w.request(path, "GET", undefined, {
        "X-Business-Id": "other-business",
      })
    ).status,
  ).toBe(404);
  const crew = createApp({
    db: w.db,
    local: true,
    env: {},
    publicUrl: "http://localhost",
    authenticate: async () => "file-crew",
  });
  const get = () =>
    crew.request("http://localhost" + path, {
      headers: {
        Authorization: "Bearer fixture",
        "X-Business-Id": "local-business",
      },
    });
  expect((await get()).status).toBe(404);
  await w.db.query("UPDATE jobs SET assigned_to='file-crew' WHERE id=$1", [
    saved.job.id,
  ]);
  expect((await get()).status).toBe(200);
  await w.db.query(
    "UPDATE jobs SET context_version=context_version+1 WHERE id=$1",
    [saved.job.id],
  );
  expect((await w.request(path)).status).toBe(404);
  const anonymous = createApp({
    db: w.db,
    env: {},
    publicUrl: "http://localhost",
    authenticate: async () => null,
  });
  expect((await anonymous.request("http://localhost" + path)).status).toBe(401);
});

test("stored corruption fails closed and legacy text-only saves remain retryable", async () => {
  const saved = await save();
  const note = noteRecord.parse(await saved.response.json());
  const id = z.string().parse(note.attachments?.[0]?.id);
  await w.db.query(
    "UPDATE note_file_chunks SET data_base64='YmFk' WHERE file_id=$1",
    [id],
  );
  expect(
    (await w.request(`/api/jobs/${saved.job.id}/notes/${note.id}/files/${id}`))
      .status,
  ).toBe(500);
  const job = await w.createJob();
  const operation = crypto.randomUUID();
  const input = {
    customerId: job.customer_id,
    contextVersion: job.context_version,
    text: "Legacy text only",
    excludeLearning: true,
  };
  const response = await w.request(`/api/jobs/${job.id}/notes`, "POST", input, {
    "Idempotency-Key": operation,
  });
  expect(response.status).toBe(201);
  const result = await response.json();
  expect(
    await (
      await w.request(`/api/jobs/${job.id}/notes`, "POST", input, {
        "Idempotency-Key": operation,
      })
    ).json(),
  ).toEqual(result);
});
