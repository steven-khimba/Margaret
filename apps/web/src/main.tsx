import { Sidebar } from "./Sidebar";
import { JobList, QuoteForm, Empty } from "./components";
import { required } from "../../../packages/domain/src/required";
import { useState, useEffect } from "react";
import { createRoot } from "react-dom/client";
import {
  ArrowUpRight,
  Mic,
  Plus,
  ArrowLeft,
  FileText,
  LoaderCircle,
  X,
} from "lucide-react";
import { formatMoney } from "../../../packages/domain/src/index";
import "./style.css";
import { api } from "./client";
import { AuthGate } from "./AuthGate";
const stage = (s: string) => s.replaceAll("_", " ");
function App() {
  const [data, setData] = useState<any>(null),
    [error, setError] = useState(""),
    [view, setView] = useState("Today"),
    [selected, setSelected] = useState<any>(null),
    [modal, setModal] = useState(""),
    [busy, setBusy] = useState(false),
    [notice, setNotice] = useState(""),
    [filter, setFilter] = useState(""),
    [menu, setMenu] = useState(false),
    [reply, setReply] = useState(""),
    [messages, setMessages] = useState<any[]>([]);
  const refresh = async () => {
    setError("");
    try {
      setData(await api("/bootstrap"));
    } catch (e) {
      setError((e as Error).message);
    }
  };
  useEffect(() => {
    void refresh();
  }, []);
  async function run(fn: () => Promise<void>) {
    setBusy(true);
    setError("");
    try {
      await fn();
      await refresh();
    } catch (e) {
      setError((e as Error).message);
    } finally {
      setBusy(false);
    }
  }
  async function openJob(id: string) {
    await run(async () => {
      setSelected(await api("/jobs/" + id));
      setView("Jobs");
    });
  }
  const pending =
    data?.actions.filter((a: any) => a.status === "awaiting_approval") || [];
  const jobs = (data?.jobs || []).filter((j: any) =>
    (j.title + " " + j.customer + " " + j.site)
      .toLowerCase()
      .includes(filter.toLowerCase()),
  );
  return (
    <div className="shell">
      <Sidebar
        open={menu}
        businessName={data?.business.name || "Your business"}
        role={data?.principal.role || "Loading account"}
        view={view}
        pendingCount={pending.length}
        onNavigate={(name) => {
          setView(name);
          setSelected(null);
          setMenu(false);
        }}
        onToggle={() => setMenu(!menu)}
      />
      <main>
        <header>
          <div>
            <h1>
              {selected
                ? selected.title
                : view === "Today"
                  ? "Your working day"
                  : view}
            </h1>
            {selected && (
              <p className="subtitle">
                {selected.customer} · {selected.site || "Site to be confirmed"}
              </p>
            )}
          </div>
          <button
            className="primary"
            aria-label="New enquiry"
            onClick={() => setModal("job")}
          >
            <Plus size={17} />
            New enquiry
          </button>
        </header>
        {data?.mode === "local" && (
          <div className="local-notice">
            Local development workspace · data is saved on this computer.
            Billing and accounting are not connected.
          </div>
        )}
        {error && (
          <div className="error" role="alert">
            {error}
            <button onClick={() => setError("")} aria-label="Dismiss error">
              <X size={16} />
            </button>
          </div>
        )}
        {notice && (
          <div className="notice" role="status">
            {notice}
            <button onClick={() => setNotice("")} aria-label="Dismiss message">
              <X size={16} />
            </button>
          </div>
        )}
        {!data && !error && (
          <p className="loading">
            <LoaderCircle size={18} />
            Getting your day ready…
          </p>
        )}
        {data && view === "Today" && (
          <>
            <div className="day-grid">
              <section className="briefing">
                <p>
                  {pending.length
                    ? `You’ve ${pending.length} quote${pending.length === 1 ? "" : "s"} ready for your approval.`
                    : jobs.length
                      ? `You’ve ${jobs.length} job${jobs.length === 1 ? "" : "s"} in your workspace. Let’s keep things moving.`
                      : "Your desk is clear. Tell me about the next job."}
                </p>
                <span>
                  {jobs.length
                    ? "Open a job to add your site notes or prepare a quote."
                    : "Start with an enquiry. We’ll keep the customer, site notes and quote together."}
                </span>
                <button
                  className="text-button"
                  onClick={() => setModal("assistant")}
                >
                  Ask Margaret
                  <ArrowUpRight size={16} />
                </button>
                <button
                  className="text-button"
                  onClick={() =>
                    pending.length ? setView("Approvals") : setModal("job")
                  }
                >
                  {pending.length ? "Review quotes" : "Add an enquiry"}
                  <ArrowUpRight size={16} />
                </button>
              </section>
              <section className="day-summary">
                <h2>On your desk</h2>
                <dl>
                  <div>
                    <dt>Open jobs</dt>
                    <dd>
                      {
                        jobs.filter(
                          (j: any) =>
                            !["completed", "cancelled"].includes(j.status),
                        ).length
                      }
                    </dd>
                  </div>
                  <div>
                    <dt>Need your approval</dt>
                    <dd>{pending.length}</dd>
                  </div>
                  <div>
                    <dt>Completed</dt>
                    <dd>
                      {jobs.filter((j: any) => j.status === "completed").length}
                    </dd>
                  </div>
                </dl>
              </section>
            </div>
            <JobList
              jobs={jobs.slice(0, 6)}
              open={(id) => {
                void openJob(id);
              }}
              title="Jobs"
            />
            <section className="talk">
              <div>
                <h2>Talk it through.</h2>
                <p>
                  Add the details while they’re fresh, even if they’re a bit
                  rough.
                </p>
              </div>
              <button onClick={() => setModal("note")}>
                <Mic size={20} />
                Add a job note
              </button>
            </section>
          </>
        )}
        {data && view === "Jobs" && !selected && (
          <>
            <label className="search">
              Find a job
              <input
                placeholder="Customer, job or address"
                value={filter}
                onChange={(e) => setFilter(e.target.value)}
              />
            </label>
            <JobList
              jobs={jobs}
              open={(id) => {
                void openJob(id);
              }}
              title="All jobs"
            />
          </>
        )}
        {data && view === "Jobs" && selected && (
          <>
            <button className="text-button" onClick={() => setSelected(null)}>
              <ArrowLeft size={16} />
              All jobs
            </button>
            <div className="detail-grid">
              <section className="panel">
                <h2>Job notebook</h2>
                <span className={"status " + selected.status}>
                  {stage(selected.status)}
                </span>
                <p>{selected.site || "No site address yet"}</p>
                {selected.notes.map((n: any) => (
                  <article className="note" key={n.id}>
                    <p>{n.body}</p>
                    <small>
                      {new Date(n.created_at).toLocaleString("en-IE")}
                    </small>
                  </article>
                ))}
                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    const f = e.currentTarget;
                    const text = String(new FormData(f).get("text"));
                    void run(async () => {
                      await api("/jobs/" + selected.id + "/notes", "POST", {
                        text,
                      });
                      setSelected(await api("/jobs/" + selected.id));
                      f.reset();
                    });
                  }}
                >
                  <label>
                    Site note
                    <textarea
                      name="text"
                      required
                      placeholder="Work needed, measurements, materials…"
                    />
                  </label>
                  <button disabled={busy}>Save note</button>
                </form>
              </section>
              <section className="panel">
                <h2>Quote and next steps</h2>
                {selected.quotes.map((q: any) => (
                  <article className="quote-row" key={q.id}>
                    <div>
                      Quote {q.version}
                      <small>{stage(q.status)}</small>
                    </div>
                    <strong>{formatMoney(Number(q.total), q.currency)}</strong>
                  </article>
                ))}
                <button onClick={() => setModal("quote")}>
                  <FileText size={16} />
                  Prepare quote
                </button>
                {selected.status === "accepted" && (
                  <button
                    onClick={() =>
                      void run(async () => {
                        await api("/jobs/" + selected.id, "PATCH", {
                          version: selected.version,
                          status: "in_progress",
                        });
                        setSelected(await api("/jobs/" + selected.id));
                      })
                    }
                  >
                    Start work
                  </button>
                )}
                {selected.status === "in_progress" && (
                  <button
                    onClick={() =>
                      void run(async () => {
                        await api("/jobs/" + selected.id, "PATCH", {
                          version: selected.version,
                          status: "completed",
                        });
                        setSelected(await api("/jobs/" + selected.id));
                      })
                    }
                  >
                    Mark work completed
                  </button>
                )}
                {selected.status === "completed" && (
                  <button
                    onClick={() =>
                      void run(async () => {
                        await api("/jobs/" + selected.id + "/invoice", "POST");
                      })
                    }
                  >
                    Prepare invoice in Xero
                  </button>
                )}
                <p className="muted">
                  Prices need your approval. No quote is emailed automatically.
                </p>
              </section>
            </div>
          </>
        )}
        {data && view === "Approvals" && (
          <section className="panel">
            <h2>Waiting for your decision</h2>
            {!pending.length && (
              <Empty
                title="Nothing waiting on you"
                text="New quotes will appear here with the exact scope and price to approve."
              />
            )}
            {pending.map((a: any) => (
              <article className="approval" key={a.id}>
                <div>
                  <span className="status">
                    Quote · version {a.payload.version}
                  </span>
                  <h3>{a.payload.title}</h3>
                  <p>{a.payload.customer}</p>
                  {a.payload.input.lines.map((l: any, i: number) => (
                    <p key={i}>
                      {l.description} · {l.quantity} ×{" "}
                      {formatMoney(l.unitMinor, a.payload.currency)}
                    </p>
                  ))}
                  <p>{a.payload.input.terms}</p>
                </div>
                <div className="decision">
                  <strong>
                    {formatMoney(a.payload.total, a.payload.currency)}
                  </strong>
                  <small>
                    Including {formatMoney(a.payload.tax, a.payload.currency)}{" "}
                    tax
                  </small>
                  <button
                    className="primary"
                    disabled={busy}
                    onClick={() =>
                      void run(async () => {
                        const r = await api(
                          "/actions/" + a.id + "/approve",
                          "POST",
                          { payloadHash: a.payload_hash },
                        );
                        setNotice(
                          "Quote approved. Share the customer link below; no email has been sent.",
                        );
                        setModal(r.result.url);
                      })
                    }
                  >
                    Approve quote
                  </button>
                  <button
                    disabled={busy}
                    onClick={() =>
                      void run(async () => {
                        await api("/actions/" + a.id + "/reject", "POST");
                      })
                    }
                  >
                    Reject
                  </button>
                </div>
              </article>
            ))}
            <h2 className="history-title">Recent decisions</h2>
            {data.actions
              .filter((a: any) => a.status !== "awaiting_approval")
              .map((a: any) => (
                <div className="quote-row" key={a.id}>
                  <div>
                    {a.payload.title}
                    <small>
                      {a.payload.customer} · {stage(a.status)}
                    </small>
                  </div>
                  {a.result?.url && (
                    <a href={a.result.url} target="_blank" rel="noreferrer">
                      Customer link <ArrowUpRight size={14} />
                    </a>
                  )}
                </div>
              ))}
          </section>
        )}
        {data && view === "Memory" && (
          <section className="panel">
            <h2>What Margaret remembers</h2>
            <p className="muted">
              Only instructions you confirm are saved here. Customer messages
              cannot change these.
            </p>
            {data.memories.map((m: any) => (
              <div className="memory" key={m.id}>
                <div>
                  <span className="status">{m.kind}</span>
                  <p>{m.body}</p>
                </div>
                <button
                  onClick={() =>
                    void run(async () => {
                      await api("/memories/" + m.id, "DELETE");
                    })
                  }
                >
                  Forget
                </button>
              </div>
            ))}
            <form
              onSubmit={(e) => {
                e.preventDefault();
                const f = e.currentTarget;
                const fd = new FormData(f);
                void run(async () => {
                  await api("/memories", "POST", {
                    body: fd.get("body"),
                    kind: fd.get("kind"),
                    confirmed: true,
                  });
                  f.reset();
                });
              }}
            >
              <label>
                Remember this
                <textarea
                  name="body"
                  required
                  placeholder="For example: keep Friday afternoons free for paperwork."
                />
              </label>
              <label>
                Type
                <select name="kind">
                  <option value="preference">Preference</option>
                  <option value="fact">Business fact</option>
                  <option value="procedure">Procedure</option>
                </select>
              </label>
              <button disabled={busy}>Confirm and remember</button>
            </form>
          </section>
        )}
        {data && view === "Settings" && (
          <section className="panel">
            <h2>Business connections</h2>
            {[
              ["Google Workspace", "Read-only Gmail pilot"],
              ["Xero", "Issued invoices and payment status"],
            ].map(([name, desc]) => (
              <div className="connection" key={name}>
                <div>
                  <h3>{name}</h3>
                  <p>{desc}</p>
                  <small>
                    {name === "Xero"
                      ? "Deferred for this pilot"
                      : data.connections.find(
                          (x: any) => x.provider === "google",
                        )?.external_id || "Not connected"}
                  </small>
                </div>
                <button
                  onClick={() =>
                    void run(async () => {
                      const connection = await api(
                        "/connections/" +
                          (name === "Xero" ? "xero" : "google") +
                          "/connect",
                        "POST",
                      );
                      if (connection.url) {
                        window.location.assign(connection.url);
                      }
                    })
                  }
                >
                  Connect
                </button>
              </div>
            ))}
            {data.connections.some((x: any) => x.provider === "google") && (
              <>
                <button
                  disabled={busy}
                  onClick={() =>
                    void run(async () => {
                      setMessages((await api("/gmail/messages")).messages);
                    })
                  }
                >
                  Check recent mail
                </button>
                <button
                  disabled={busy}
                  onClick={() =>
                    void run(async () => {
                      await api("/connections/google", "DELETE");
                      setMessages([]);
                    })
                  }
                >
                  Remove stored Gmail access
                </button>
                <p className="muted">
                  Shows up to 10 recent inbox messages. Import only the customer
                  enquiries you choose. This connection cannot send mail.
                </p>
                {messages.map((m) => (
                  <article className="mail-message" key={m.id}>
                    <h3>{m.subject || "No subject"}</h3>
                    <p>{m.from}</p>
                    <p>{m.snippet}</p>
                    <button
                      disabled={busy}
                      onClick={() =>
                        void run(async () => {
                          const j = await api(
                            "/gmail/messages/" + m.id + "/import",
                            "POST",
                          );
                          setSelected(await api("/jobs/" + j.id));
                          setView("Jobs");
                        })
                      }
                    >
                      Import as enquiry
                    </button>
                  </article>
                ))}
              </>
            )}
            <h2>Business records</h2>
            <p>
              {data.business.name} · {data.business.country} ·{" "}
              {data.business.currency}
            </p>
            <button
              onClick={() =>
                void run(async () => {
                  const result = await api("/export");
                  const url = URL.createObjectURL(
                    new Blob([JSON.stringify(result, null, 2)], {
                      type: "application/json",
                    }),
                  );
                  const a = document.createElement("a");
                  a.href = url;
                  a.download = "margaret-export.json";
                  a.click();
                  URL.revokeObjectURL(url);
                })
              }
            >
              Export business data
            </button>
            <p className="muted">
              Subscription checkout will be enabled after the closed pilot.
            </p>
          </section>
        )}
      </main>
      {modal && (
        <div className="overlay">
          <section
            role="dialog"
            aria-modal="true"
            aria-label={
              modal.startsWith("http")
                ? "Customer quote link"
                : modal === "job"
                  ? "New enquiry"
                  : modal === "quote"
                    ? "Prepare quote"
                    : "Add a note"
            }
            className="dialog"
          >
            <button
              className="close"
              aria-label="Close dialog"
              onClick={() => setModal("")}
            >
              <X size={20} />
            </button>
            {modal === "job" && (
              <>
                <h2>Tell me about the job.</h2>
                <p>Just the basics. The rest can come later.</p>
                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    const fd = new FormData(e.currentTarget);
                    void run(async () => {
                      const j = await api(
                        "/jobs",
                        "POST",
                        Object.fromEntries(fd),
                      );
                      setModal("");
                      setSelected(await api("/jobs/" + j.id));
                      setView("Jobs");
                    });
                  }}
                >
                  <label>
                    Customer
                    <input name="customer" required />
                  </label>
                  <label>
                    Email
                    <input name="email" type="email" />
                  </label>
                  <label>
                    Work requested
                    <input name="title" required />
                  </label>
                  <label>
                    Site address
                    <input name="site" />
                  </label>
                  <label>
                    Trade
                    <select name="trade">
                      <option value="painting">Painting</option>
                      <option value="plumbing">Plumbing</option>
                      <option value="tree_garden">Tree and garden work</option>
                    </select>
                  </label>
                  <button className="primary" disabled={busy}>
                    Save enquiry
                  </button>
                </form>
              </>
            )}
            {modal === "quote" && (
              <QuoteForm
                currency={data.business.currency}
                busy={busy}
                submit={(lines: any, terms: string) =>
                  void run(async () => {
                    await api(
                      "/jobs/" + selected.id + "/quotes",
                      "POST",
                      {
                        version: (selected.quotes[0]?.version || 0) + 1,
                        lines,
                        terms,
                      },
                      crypto.randomUUID(),
                    );
                    setModal("");
                    setSelected(null);
                    setView("Approvals");
                  })
                }
              />
            )}
            {modal === "assistant" && (
              <>
                <h2>Talk it through.</h2>
                <p>
                  Margaret can discuss your jobs and confirmed preferences. This
                  conversation cannot change records or contact customers.
                </p>
                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    const message = String(
                      new FormData(e.currentTarget).get("message"),
                    );
                    void run(async () => {
                      const result = await api(
                        "/assistant",
                        "POST",
                        { message },
                        crypto.randomUUID(),
                      );
                      setReply(result.text);
                    });
                  }}
                >
                  <label>
                    Your message
                    <textarea name="message" required maxLength={4000} />
                  </label>
                  <button disabled={busy}>
                    {busy ? "Thinking…" : "Ask Margaret"}
                  </button>
                </form>
                {reply && <p className="assistant-reply">{reply}</p>}
              </>
            )}
            {modal === "note" && (
              <>
                <h2>Keep the details together.</h2>
                <p>
                  Choose a job to add a written site note. Live voice and audio
                  upload are not connected yet.
                </p>
                {jobs.map((j: any) => (
                  <button
                    className="job-choice"
                    key={j.id}
                    onClick={() => {
                      setModal("");
                      void openJob(j.id);
                    }}
                  >
                    {j.title}
                    <ArrowUpRight size={16} />
                  </button>
                ))}
                {!jobs.length && (
                  <button onClick={() => setModal("job")}>
                    Create your first enquiry
                  </button>
                )}
              </>
            )}
            {modal.startsWith("http") && (
              <>
                <h2>Your quote is ready.</h2>
                <p>
                  It has not been emailed. Share this link with the customer.
                </p>
                <a
                  className="customer-link"
                  href={modal}
                  target="_blank"
                  rel="noreferrer"
                >
                  Open customer quote <ArrowUpRight size={16} />
                </a>
                <button
                  onClick={() => {
                    void navigator.clipboard
                      .writeText(modal)
                      .then(() => setNotice("Customer link copied."))
                      .catch(() =>
                        setError(
                          "Could not copy the link. Open the customer quote instead.",
                        ),
                      );
                  }}
                >
                  Copy customer link
                </button>
              </>
            )}
          </section>
        </div>
      )}
    </div>
  );
}
createRoot(required(document.getElementById("root"))).render(
  <AuthGate>
    <App />
  </AuthGate>,
);
