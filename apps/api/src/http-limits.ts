import { bodyLimit } from "hono/body-limit";
import { every, except } from "hono/combine";

const noteUpload = (path: string, method: string) =>
  method === "POST" &&
  (path === "/api/voice/attachments" ||
    /^\/api\/jobs\/[^/]+\/notes$/.test(path));
// Notes can atomically save bounded files; other JSON requests keep their original limit.
export const applicationBodyLimit = every(
  bodyLimit({ maxSize: 8 * 1024 * 1024 }),
  except(
    (c) => noteUpload(c.req.path, c.req.method),
    bodyLimit({ maxSize: 1024 * 1024 }),
  ),
  except(
    (c) =>
      noteUpload(c.req.path, c.req.method) ||
      (c.req.path === "/api/document-assets" && c.req.method === "POST"),
    bodyLimit({ maxSize: 128 * 1024 }),
  ),
);
