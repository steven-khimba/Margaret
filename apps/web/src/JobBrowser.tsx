import { useEffect, useState } from "react";
import { z } from "zod";
import { jobRecord } from "../../../packages/domain/src/contracts";
import { api } from "./client";
import { JobList } from "./components";

export function JobBrowser({
  jobs,
  archived,
  changeView,
  open,
}: {
  jobs: z.infer<typeof jobRecord>[];
  archived: boolean;
  changeView: (archived: boolean) => void;
  open: (id: string) => void;
}) {
  const [stored, setStored] = useState<z.infer<typeof jobRecord>[]>([]);
  const [filter, setFilter] = useState("");
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState("");
  const [retry, setRetry] = useState(0);
  useEffect(() => {
    if (!archived) {
      return;
    }
    let live = true;
    Promise.resolve()
      .then(async () => {
        if (!live) {
          return;
        }
        setLoading(true);
        setError("");
        return api("/jobs?archived=true");
      })
      .then((value) => {
        if (!live) {
          return;
        }
        const parsed = z.array(jobRecord).parse(value);
        if (live) {
          setStored(parsed);
        }
      })
      .catch(() => {
        if (live) {
          setError(
            "Couldn’t load archived jobs. Try again when you’re connected.",
          );
        }
      })
      .finally(() => {
        if (live) {
          setLoading(false);
        }
      });
    return () => {
      live = false;
    };
  }, [archived, retry]);
  const visible = (archived ? stored : jobs).filter((job) =>
    (job.title + " " + job.customer + " " + job.site)
      .toLowerCase()
      .includes(filter.toLowerCase()),
  );
  return (
    <>
      <div className="job-archive-actions" role="group" aria-label="Job list">
        <button aria-pressed={!archived} onClick={() => changeView(false)}>
          Active jobs
        </button>
        <button aria-pressed={archived} onClick={() => changeView(true)}>
          Archived jobs
        </button>
      </div>
      <label className="search">
        Find a job
        <input
          placeholder="Customer, job or address"
          value={filter}
          onChange={(event) => setFilter(event.target.value)}
        />
      </label>
      {archived && loading && <p role="status">Loading archived jobs…</p>}
      {archived && error && (
        <div role="alert">
          <p>{error}</p>
          <button onClick={() => setRetry(retry + 1)}>Try again</button>
        </div>
      )}
      {(!archived || (!loading && !error)) && (
        <JobList
          jobs={visible}
          open={open}
          title={archived ? "Archived jobs" : "Active jobs"}
          emptyTitle={
            filter
              ? "No matching jobs"
              : archived
                ? "No archived jobs"
                : "No active jobs"
          }
          emptyText={
            filter
              ? "Try another customer, job or address."
              : archived
                ? "Jobs you archive stay here with their notes and documents."
                : "Add an enquiry when new work comes in. Archived jobs are kept separately."
          }
        />
      )}
    </>
  );
}
