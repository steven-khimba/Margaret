import { z } from "zod";
import type { Database } from "../../../packages/db/src/index";
import type { Principal } from "../../../packages/domain/src/index";
import {
  jobSearchRecord,
  jobSearchFolds,
  foldJobSearch,
  jobSearchExcerpt,
  voiceJobWindow,
  type JobSearchInput,
} from "../../../packages/domain/src/job-search";
import { fail } from "./http-error";

const fields =
  "j.id,j.customer_id,j.context_version,j.title,j.customer,j.site,j.trade,j.status,j.scheduled_at,j.time_zone,j.duration_minutes,j.archived_at";
const currentNote =
  "n.business_id=j.business_id AND n.job_id=j.id AND n.customer_id=j.customer_id AND n.context_version=j.context_version AND n.status='active'";
const foldedField = (field: string) =>
  jobSearchFolds.reduce<string>(
    (expression, [from, to]) =>
      `replace(${expression},'${from.replaceAll("'", "''")}','${to.replaceAll("'", "''")}')`,
    `lower(${field})`,
  );
const literalTerm = (term: string) =>
  "%" + foldJobSearch(term).replace(/[!%_]/g, "!$&") + "%";

/** Each keyword must occur in the job or one of its current, identity-bound notes. */
export async function searchJobs(
  tx: Database,
  p: Principal,
  input: JobSearchInput,
  limit = 20,
  maxBytes = 32768,
) {
  if (p.role === "crew") {
    fail(403, "Office access required");
  }
  const values: (string | number)[] = [p.businessId];
  const clauses = ["j.business_id=$1"];
  const parameter = (value: string | number) => {
    values.push(value);
    return "$" + values.length;
  };
  if (!input.includeArchived) {
    clauses.push("j.archived_at IS NULL");
  }
  if (input.scheduledFrom) {
    clauses.push(
      "j.scheduled_at>=" +
        parameter(new Date(input.scheduledFrom).toISOString()),
    );
  }
  if (input.scheduledBefore) {
    clauses.push(
      "j.scheduled_at<" +
        parameter(new Date(input.scheduledBefore).toISOString()),
    );
  }
  for (const term of new Set(input.terms.map(foldJobSearch))) {
    const token = parameter(literalTerm(term));
    const like = (field: string) =>
      `${foldedField(field)} LIKE ${token} ESCAPE '!'`;
    clauses.push(
      "(" +
        ["j.title", "j.customer", "j.site", "j.trade"]
          .map(like)
          .concat(
            `EXISTS (SELECT 1 FROM notes n WHERE ${currentNote} AND ${like("n.body")})`,
          )
          .join(" OR ") +
        ")",
    );
  }
  const where = clauses.join(" AND ");
  const count = z
    .object({ total: z.coerce.number().int().nonnegative() })
    .parse(
      (
        await tx.query(
          "SELECT count(*) AS total FROM jobs j WHERE " + where,
          values,
        )
      ).rows[0],
    ).total;
  const jobs = z
    .array(jobSearchRecord)
    .parse(
      (
        await tx.query(
          `SELECT ${fields} FROM jobs j WHERE ${where} ORDER BY CASE WHEN j.scheduled_at IS NULL THEN 1 ELSE 0 END,j.scheduled_at DESC,j.created_at DESC,j.id LIMIT ${parameter(limit)} OFFSET ${parameter(input.offset)}`,
          values,
        )
      ).rows,
    );
  const results = [];
  for (const job of jobs) {
    // Matching excerpts explain why an older job was found without exporting its notebook.
    const excerpts = input.terms.length
      ? z
          .array(z.object({ body: z.string() }))
          .parse(
            (
              await tx.query(
                "SELECT n.body FROM notes n WHERE n.business_id=$1 AND n.job_id=$2 AND n.customer_id=$3 AND n.context_version=$4 AND n.status='active'" +
                  " AND (" +
                  input.terms
                    .map(
                      (_, index) =>
                        `${foldedField("n.body")} LIKE $${index + 5} ESCAPE '!'`,
                    )
                    .join(" OR ") +
                  ")" +
                  " ORDER BY n.created_at DESC,n.id LIMIT 3",
                [
                  p.businessId,
                  job.id,
                  job.customer_id,
                  job.context_version,
                  ...input.terms.map(literalTerm),
                ],
              )
            ).rows,
          )
      : [];
    results.push({
      ...job,
      noteExcerpts: excerpts.map((note) =>
        jobSearchExcerpt(note.body, input.terms),
      ),
    });
  }
  // Function outputs travel over the native data channel. Count and continuation
  // refer to the records actually returned, including when multibyte text fills a page.
  while (
    new TextEncoder().encode(JSON.stringify(results)).byteLength > maxBytes
  ) {
    results.pop();
  }
  const next = input.offset + results.length;
  return {
    jobs: results,
    total: count,
    nextOffset: next < count ? next : null,
    dateBasis: "scheduled_at",
    ...input,
  };
}

export async function voiceJobOverview(
  tx: Database,
  p: Principal,
  now: number,
) {
  const window = voiceJobWindow(now);
  const result = await searchJobs(
    tx,
    p,
    {
      terms: [],
      scheduledFrom: window.from,
      scheduledBefore: window.before,
      includeArchived: false,
      offset: 0,
    },
    100,
    65536,
  );
  return { ...result, asOf: new Date(now).toISOString() };
}
