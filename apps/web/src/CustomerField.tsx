import { useEffect, useState } from "react";
import { z } from "zod";
import { api } from "./client";
export const customersSchema = z.array(
  z.object({
    id: z.string(),
    name: z.string(),
    email: z.string(),
    site: z.string(),
  }),
);
export function CustomerField() {
  const [customers, setCustomers] = useState<z.infer<typeof customersSchema>>(
    [],
  );
  const [selected, setSelected] = useState("");
  const [error, setError] = useState("");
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
          setError(
            "Existing customers could not be loaded. Try reopening this form.",
          );
        }
      });
    return () => {
      live = false;
    };
  }, []);
  const customer = customers.find((c) => c.id === selected);
  return (
    <>
      <label>
        Customer record
        <select value={selected} onChange={(e) => setSelected(e.target.value)}>
          <option value="">Create a separate customer</option>
          {customers.map((c) => (
            <option key={c.id} value={c.id}>
              {c.name} · {c.site || c.email || c.id.slice(0, 8)} ·{" "}
              {c.id.slice(-6)}
            </option>
          ))}
        </select>
      </label>
      {error && <p role="alert">{error}</p>}
      {customer ? (
        <>
          <input type="hidden" name="customer" value={customer.name} />
          <input type="hidden" name="customerId" value={customer.id} />
          <p>
            {customer.name} ·{" "}
            {customer.site || customer.email || "No contact details"}
          </p>
        </>
      ) : (
        <label>
          Customer name
          <input name="customer" required maxLength={160} />
        </label>
      )}
    </>
  );
}
