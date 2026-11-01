// Isolated Wrangler entrypoint for local runtime verification. Never deploy this fixture.
import worker from "../../apps/api/src/worker";
export { BusinessWorkspace } from "../../apps/api/src/workspace-object";
const codes = new Map<string, string>();
export default {
  async fetch(
    request: Request,
    env: Parameters<typeof worker.fetch>[1],
    ctx: Parameters<typeof worker.fetch>[2],
  ) {
    const url = new URL(request.url);
    if (url.pathname === "/test/code") {
      return Response.json({
        code: codes.get(url.searchParams.get("email") || ""),
      });
    }
    // workerd does not implement regional namespaces. Keep real storage and
    // routing; jurisdiction placement is verified separately in the live binding.
    if (env.WORKSPACES) {
      Object.defineProperty(env.WORKSPACES, "jurisdiction", {
        value: () => env.WORKSPACES,
        configurable: true,
      });
    }
    return worker.fetch(
      request,
      {
        ...env,
        AUTH_EMAIL_FROM: "test@example.test",
        EMAIL: {
          async send(message) {
            const code = message.text.match(/code is (\d{6})/u)?.[1];
            if (!code) {
              throw new Error("Test email has no code");
            }
            codes.set(message.to, code);
          },
        },
      },
      ctx,
    );
  },
};
