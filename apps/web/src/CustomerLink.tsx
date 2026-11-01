import { useState, useEffect } from "react";
import { api } from "./client";
import { customersSchema } from "./CustomerField";
import type { z } from "zod";
export function CustomerLink({
  job,
  refreshed,
}: {
  job: { id: string; version: number; customer_id?: string | null | undefined };
  refreshed: () => Promise<void>;
}) {
  const [customers, setCustomers] = useState<z.infer<typeof customersSchema>>(
    [],
  );
  const [selected, setSelected] = useState(job.customer_id ?? "");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  useEffect(() => {
    let live = true;
    api("/customers")
      .then((value) => {
        if (live) {
          setCustomers(customersSchema.parse(value));
        }
      })
      .catch(() => {
        if (live) {
          setError("Customer records could not be loaded.");
        }
      });
    return () => {
      live = false;
    };
  }, []);
  async function link() {
    setBusy(true);
    setError("");
    try {
      await api("/jobs/" + job.id + "/customer", "POST", {
        version: job.version,
        customerId: selected,
      });
      await refreshed();
    } catch (e) {
      setError(e instanceof Error ? e.message : "Could not link customer.");
    } finally {
      setBusy(false);
    }
  }
  return (
    <details>
      <summary>Customer record</summary>
      <label>
        Link this job to
        <select value={selected} onChange={(e) => setSelected(e.target.value)}>
          {customers.map((c) => (
            <option key={c.id} value={c.id}>
              {c.name} · {c.site || c.email || c.id.slice(0, 8)} ·{" "}
              {c.id.slice(-6)}
            </option>
          ))}
        </select>
      </label>
      <p>
        Changing the customer starts fresh job memory and clears this form’s
        unsaved note. Existing learned details require review and stay out of
        the new customer’s context.
      </p>
      <button
        disabled={busy || !selected || selected === job.customer_id}
        onClick={() => {
          link().catch(() => setError("Could not finish linking."));
        }}
      >
        Confirm customer link
      </button>
      {error && <p role="alert">{error}</p>}
    </details>
  );
}
