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
  const body = await r.json();
  if (r.status === 401) {
    window.dispatchEvent(new Event("margaret:unauthorized"));
  }
  if (!r.ok) {
    throw new Error(body.error || "Request failed");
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
