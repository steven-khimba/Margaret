// Bind the workerd builtin to Cloudflare's published module declarations without
// adding Worker globals to the browser/Node TypeScript compilation.
declare module "cloudflare:workers" {
  import type { CloudflareWorkersModule } from "@cloudflare/workers-types";
  export const DurableObject: typeof CloudflareWorkersModule.DurableObject;
}
