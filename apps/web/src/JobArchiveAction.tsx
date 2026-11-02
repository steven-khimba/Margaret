import { useEffect, useRef, useState } from "react";
import type { z } from "zod";
import type { jobArchiveInput } from "../../../packages/domain/src/job-archive";
import { jobRecord } from "../../../packages/domain/src/contracts";
import { api } from "./client";

export function JobArchiveAction({
  job,
  changed,
}: {
  job: z.infer<typeof jobRecord>;
  changed: (archived: boolean) => Promise<void>;
}) {
  const [confirming, setConfirming] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const pending = useRef<z.infer<typeof jobArchiveInput> | null>(null);
  const live = useRef(true);
  useEffect(
    () => () => {
      live.current = false;
    },
    [],
  );
  const archived = Boolean(job.archived_at);
  const title = archived ? "Restore job" : "Archive job";
  async function save() {
    if (busy || !job.customer_id || !job.context_version) {
      return;
    }
    const input = pending.current ?? {
      operation: crypto.randomUUID(),
      version: job.version,
      customerId: job.customer_id,
      contextVersion: job.context_version,
      archived: !archived,
    };
    pending.current = input;
    setBusy(true);
    setError("");
    try {
      const result = jobRecord.parse(
        await api("/jobs/" + job.id + "/archive", "POST", input),
      );
      if (
        result.id !== job.id ||
        result.customer_id !== input.customerId ||
        result.context_version !== input.contextVersion ||
        result.version !== input.version + 1 ||
        Boolean(result.archived_at) !== input.archived
      ) {
        throw new Error("Couldn’t verify the saved job.");
      }
      if (live.current) {
        await changed(input.archived);
      }
    } catch (failure) {
      if (live.current) {
        setError(
          (failure instanceof Error
            ? failure.message
            : "Couldn’t confirm the change.") +
            " Retry safely, or reopen and refresh the job to check its current state.",
        );
      }
    } finally {
      if (live.current) {
        setBusy(false);
      }
    }
  }
  return (
    <section className="panel job-archive-panel">
      <h2>{archived ? "Archived job" : "Archive job"}</h2>
      <p>
        {archived
          ? "This job is archived. Its notes and documents are kept."
          : "Move this job out of your active lists. Notes and documents are kept, and you can restore it later."}
      </p>
      {confirming ? (
        <div role="group" aria-label={title + " confirmation"}>
          <p>
            {archived ? "Restore" : "Archive"} “{job.title}”?
          </p>
          <div className="job-archive-actions">
            <button
              disabled={busy}
              onClick={() => {
                save().catch(() => setError("Couldn’t complete the change."));
              }}
            >
              {busy ? "Saving…" : title}
            </button>
            <button disabled={busy} onClick={() => setConfirming(false)}>
              Cancel
            </button>
          </div>
        </div>
      ) : (
        <button
          onClick={() => setConfirming(true)}
          disabled={!job.customer_id || !job.context_version}
        >
          {title}
        </button>
      )}
      {error && <p role="alert">{error}</p>}
    </section>
  );
}
