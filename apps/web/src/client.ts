import { z } from "zod";
export async function api(
  path: string,
  method = "GET",
  data?: unknown,
  key?: string,
) {
  const businessId = localStorage.getItem("margaret.business");
  const r = await fetch("/api" + path, {
    credentials: "same-origin",
    method,
    headers: {
      "Content-Type": "application/json",
      ...(businessId ? { "X-Business-Id": businessId } : {}),
      ...(key ? { "Idempotency-Key": key } : {}),
    },
    ...(data ? { body: JSON.stringify(data) } : {}),
  });
  const body: unknown = await r.json();
  if (r.status === 401) {
    window.dispatchEvent(new Event("margaret:unauthorized"));
  }
  if (!r.ok) {
    throw new Error(
      z.object({ error: z.string() }).safeParse(body).data?.error ||
        "Request failed",
    );
  }
  return body;
}

export async function authRequest(
  path: string,
  method = "GET",
  data?: unknown,
): Promise<unknown> {
  const response = await fetch("/auth" + path, {
    method,
    credentials: "same-origin",
    headers: { "Content-Type": "application/json" },
    ...(data === undefined ? {} : { body: JSON.stringify(data) }),
  });
  if (!response.ok) {
    throw new Error(
      response.status === 429
        ? "Too many attempts. Wait a minute and try again."
        : "Sign-in could not be completed. Please try again.",
    );
  }
  return response.json();
}

// Keep the key after an uncertain outcome, including response validation failure.
// This instance belongs to one mounted account workspace and survives dialog changes.
export function createRetryableRequest() {
  const pending = new Map<string, string>();
  return async function request<T>(
    path: string,
    data: unknown,
    parse: (value: unknown) => T,
  ): Promise<T> {
    const scope = JSON.stringify([
      localStorage.getItem("margaret.business"),
      path,
      data,
    ]);
    let key = pending.get(scope);
    if (!key) {
      key = crypto.randomUUID();
      pending.set(scope, key);
    }
    const result = parse(await api(path, "POST", data, key));
    if (pending.get(scope) === key) {
      pending.delete(scope);
    }
    return result;
  };
}

export async function downloadNoteFile(
  jobId: string,
  noteId: string,
  file: { id: string; name: string; byteCount: number; hash: string },
  signal: AbortSignal,
) {
  const businessId = localStorage.getItem("margaret.business");
  const response = await fetch(
    "/api/jobs/" +
      encodeURIComponent(jobId) +
      "/notes/" +
      encodeURIComponent(noteId) +
      "/files/" +
      encodeURIComponent(file.id),
    {
      credentials: "same-origin",
      signal,
      headers: businessId ? { "X-Business-Id": businessId } : {},
    },
  );
  if (response.status === 401) {
    window.dispatchEvent(new Event("margaret:unauthorized"));
  }
  if (!response.ok) {
    throw new Error("Attachment unavailable");
  }
  const bytes = await response.arrayBuffer();
  if (
    localStorage.getItem("margaret.business") !== businessId ||
    bytes.byteLength !== file.byteCount ||
    bytes.byteLength > 5 * 1024 * 1024
  ) {
    throw new Error("Attachment changed");
  }
  const hash = Array.from(
    new Uint8Array(await crypto.subtle.digest("SHA-256", bytes)),
  )
    .map((v) => v.toString(16).padStart(2, "0"))
    .join("");
  signal.throwIfAborted();
  if (localStorage.getItem("margaret.business") !== businessId) {
    throw new Error("Attachment account changed");
  }
  if (hash !== file.hash) {
    throw new Error("Attachment fingerprint mismatch");
  }
  const url = URL.createObjectURL(
    new Blob([bytes], { type: "application/octet-stream" }),
  );
  const link = document.createElement("a");
  link.href = url;
  link.download = file.name;
  link.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}
