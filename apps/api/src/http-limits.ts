import { bodyLimit } from "hono/body-limit";
import { every, except } from "hono/combine";

// Photos alone have a larger bound; ordinary JSON requests retain their original limit.
export const applicationBodyLimit = every(
  bodyLimit({ maxSize: 1024 * 1024 }),
  except(
    (c) => c.req.path === "/api/document-assets" && c.req.method === "POST",
    bodyLimit({ maxSize: 128 * 1024 }),
  ),
);
