import { z } from "zod";
import type { createOpenAPIPaths } from "./openapi-builder";
import { required } from "../packages/domain/src/required";
import { jobArchiveInput } from "../packages/domain/src/job-archive";

export function addJobArchivePaths({
  paths,
  route,
}: ReturnType<typeof createOpenAPIPaths>) {
  route(
    "/api/jobs",
    "get",
    "List active jobs, or archived jobs with archived=true",
  );
  required(required(paths["/api/jobs"]).get).parameters = [
    {
      name: "archived",
      in: "query",
      required: false,
      schema: { type: "string", enum: ["true", "false"], default: "false" },
    },
  ];
  route(
    "/api/jobs/{id}/archive",
    "post",
    "Archive or restore a job without changing its stage or records",
    z.toJSONSchema(jobArchiveInput),
  );
}
