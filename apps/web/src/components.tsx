import type { z } from "zod";
import type { jobRecord } from "../../../packages/domain/src/contracts";
import type { QuoteLines } from "../../../packages/domain/src/index";
import { useState } from "react";
import { ArrowUpRight } from "lucide-react";
import {
  formatMoney,
  totals,
  QuoteInput,
} from "../../../packages/domain/src/index";
const stage = (s: string) => s.replaceAll("_", " ");
export function Empty({ title, text }: { title: string; text: string }) {
  return (
    <div className="empty">
      <h3>{title}</h3>
      <p>{text}</p>
    </div>
  );
}
export function JobList({
  jobs,
  open,
  title,
  emptyTitle,
  emptyText,
}: {
  jobs: z.infer<typeof jobRecord>[];
  open: (id: string) => void;
  title: string;
  emptyTitle?: string | undefined;
  emptyText?: string | undefined;
}) {
  return (
    <section className="job-list">
      <div className="section-head">
        <h2>{title}</h2>
      </div>
      {!jobs.length ? (
        <Empty
          title={emptyTitle ?? "Every job starts with a conversation."}
          text={
            emptyText ??
            "Add your first enquiry to keep the customer, site visit and quote in one place."
          }
        />
      ) : (
        jobs.map((j) => (
          <button className="job" key={j.id} onClick={() => open(j.id)}>
            <span className="customer-initial">{j.customer[0]}</span>
            <span className="job-name">
              <strong>{j.title}</strong>
              <small>
                {j.customer} · {j.site || "Address to be confirmed"}
              </small>
            </span>
            <span className={"status " + j.status}>{stage(j.status)}</span>
            <ArrowUpRight size={17} />
          </button>
        ))
      )}
    </section>
  );
}
export function QuoteForm({
  currency,
  busy,
  submit,
}: {
  currency: string;
  busy: boolean;
  submit: (lines: QuoteLines, terms: string, excludeLearning: boolean) => void;
}) {
  const [lines, setLines] = useState([
      { description: "", quantity: 1, unitMinor: 0, taxBps: 0 },
    ]),
    [terms, setTerms] = useState(
      "Valid for 30 days. Additional work requires agreement.",
    );
  const [excludeLearning, setExcludeLearning] = useState(false);
  const parsed = QuoteInput.safeParse({
    version: 1,
    lines,
    terms,
    excludeLearning,
  });
  const sum = parsed.success ? totals(parsed.data.lines) : null;
  return (
    <>
      <h2>Prepare the quote.</h2>
      <form
        onSubmit={(e) => {
          e.preventDefault();
          if (parsed.success) {
            submit(parsed.data.lines, parsed.data.terms, excludeLearning);
          }
        }}
      >
        {lines.map((l, i) => (
          <fieldset key={i}>
            <legend>Work item {i + 1}</legend>
            <label>
              Work description
              <input
                required
                value={l.description}
                onChange={(e) =>
                  setLines(
                    lines.map((x, k) =>
                      k === i ? { ...x, description: e.target.value } : x,
                    ),
                  )
                }
              />
            </label>
            <div className="form-row">
              <label>
                Quantity
                <input
                  type="number"
                  min="1"
                  max="10000"
                  required
                  value={l.quantity}
                  onChange={(e) =>
                    setLines(
                      lines.map((x, k) =>
                        k === i
                          ? { ...x, quantity: Number(e.target.value) }
                          : x,
                      ),
                    )
                  }
                />
              </label>
              <label>
                Unit price ({currency})
                <input
                  type="number"
                  min="0"
                  max="1000000"
                  step="0.01"
                  required
                  value={l.unitMinor / 100}
                  onChange={(e) =>
                    setLines(
                      lines.map((x, k) =>
                        k === i
                          ? {
                              ...x,
                              unitMinor: Math.round(
                                Number(e.target.value) * 100,
                              ),
                            }
                          : x,
                      ),
                    )
                  }
                />
              </label>
              <label>
                Tax %
                <input
                  type="number"
                  min="0"
                  max="100"
                  step="0.01"
                  value={l.taxBps / 100}
                  onChange={(e) =>
                    setLines(
                      lines.map((x, k) =>
                        k === i
                          ? {
                              ...x,
                              taxBps: Math.round(Number(e.target.value) * 100),
                            }
                          : x,
                      ),
                    )
                  }
                />
              </label>
            </div>
          </fieldset>
        ))}
        <button
          type="button"
          onClick={() =>
            setLines([
              ...lines,
              { description: "", quantity: 1, unitMinor: 0, taxBps: 0 },
            ])
          }
        >
          Add work item
        </button>
        <label>
          Terms
          <textarea value={terms} onChange={(e) => setTerms(e.target.value)} />
        </label>
        <p className="quote-total">
          Total{" "}
          <strong>
            {sum ? formatMoney(sum.total, currency) : "Complete the work items"}
          </strong>
        </p>
        <p className="muted">
          Confirm tax treatment with your business settings. No tax rate is
          assumed.
        </p>
        <label className="checkbox-field">
          <input
            type="checkbox"
            checked={excludeLearning}
            onChange={(e) => setExcludeLearning(e.target.checked)}
          />{" "}
          Don’t learn from this quote
        </label>
        <button className="primary" disabled={busy || !parsed.success}>
          Send to approvals
        </button>
      </form>
    </>
  );
}
