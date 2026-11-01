interface SiteEnvironment {
  ASSETS: { fetch(request: Request): Promise<Response> };
}
export default {
  async fetch(request: Request, env: SiteEnvironment): Promise<Response> {
    const url = new URL(request.url);
    if (url.pathname === "/health") {
      return Response.json({
        ok: true,
        service: "margaret-public-site",
        workspace: "not_configured",
      });
    }
    if (url.pathname === "/api" || url.pathname.startsWith("/api/")) {
      return Response.json(
        {
          error:
            "The hosted workspace is not configured yet. No development account is exposed.",
        },
        { status: 503, headers: { "Cache-Control": "no-store" } },
      );
    }
    if (url.pathname === "/app" || url.pathname.startsWith("/app/")) {
      return Response.redirect(new URL("/workspace", url).toString(), 302);
    }
    const asset = await env.ASSETS.fetch(
        request.method === "HEAD"
          ? new Request(request, { method: "GET" })
          : request,
      ),
      headers = new Headers(asset.headers);
    headers.set("X-Content-Type-Options", "nosniff");
    headers.set("Referrer-Policy", "strict-origin-when-cross-origin");
    headers.set("X-Frame-Options", "DENY");
    headers.set(
      "Permissions-Policy",
      "camera=(), microphone=(), geolocation=()",
    );
    headers.set("Strict-Transport-Security", "max-age=31536000");
    if ([204, 205, 304].includes(asset.status)) {
      return new Response(null, { status: asset.status, headers });
    }
    if (asset.headers.get("Content-Type")?.includes("text/html")) {
      const html = await asset.text();
      const hashes: string[] = [];
      for (const match of html.matchAll(
        /<script\b[^>]*>([\s\S]*?)<\/script>/g,
      )) {
        const script = match[1];
        if (!script?.trim()) {
          continue;
        }
        const bytes = new Uint8Array(
          await crypto.subtle.digest(
            "SHA-256",
            new TextEncoder().encode(script),
          ),
        );
        hashes.push("'sha256-" + btoa(String.fromCharCode(...bytes)) + "'");
      }
      headers.set(
        "Content-Security-Policy",
        "default-src 'self'; script-src 'self' " +
          hashes.join(" ") +
          "; style-src 'self' 'unsafe-inline' https://fonts.googleapis.com; font-src 'self' https://fonts.gstatic.com; img-src 'self' data:; connect-src 'self'; frame-ancestors 'none'; base-uri 'self'; form-action 'self'",
      );
      return new Response(request.method === "HEAD" ? null : html, {
        status: asset.status,
        headers,
      });
    }
    return new Response(request.method === "HEAD" ? null : asset.body, {
      status: asset.status,
      headers,
    });
  },
};
