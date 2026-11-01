import { ConversationPanel } from "./LearningConversation";
import { useEffect, useState } from "react";
import { z } from "zod";
import { api, createRetryableRequest } from "./client";
import { customersSchema } from "./CustomerField";
import type { LearningContext } from "../../../packages/domain/src/learning";

const memoriesSchema = z.object({
  memories: z.array(
    z.object({
      id: z.string(),
      body: z.string(),
      kind: z.string(),
      status: z.string(),
      version: z.number(),
      evidence_count: z.number(),
      source: z.string(),
    }),
  ),
});
const settingsSchema = z.object({
  enabled: z.number(),
  generation: z.number(),
  available: z.boolean(),
  used: z.number(),
  cap: z.number(),
  mode: z.string().optional(),
});
function query(context: LearningContext) {
  return (
    "?" +
    new URLSearchParams(
      Object.entries(context).flatMap(([key, value]) =>
        value === undefined ? [] : [[key, String(value)]],
      ),
    ).toString()
  );
}
export function LearningWorkspace({
  jobs,
  owner = true,
}: {
  jobs: {
    id: string;
    title: string;
    customer: string;
    customer_id?: string | null | undefined;
    context_version?: number | undefined;
  }[];
  owner?: boolean;
}) {
  const [customers, setCustomers] = useState<z.infer<typeof customersSchema>>(
    [],
  );
  const [scope, setScope] = useState("business");
  const [label, setLabel] = useState("Business-wide");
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
          setError("Customers could not be loaded.");
        }
      });
    return () => {
      live = false;
    };
  }, []);
  const [context, setContext] = useState<LearningContext>({});
  function selectScope(value: string) {
    setScope(value);
    if (value.startsWith("job:")) {
      const job = jobs.find((j) => j.id === value.slice(4));
      setLabel(job ? `${job.customer} · ${job.title}` : "Job");
      setContext({
        jobId: value.slice(4),
        ...(job?.customer_id ? { customerId: job.customer_id } : {}),
        ...(job?.context_version
          ? { contextVersion: job.context_version }
          : {}),
      });
    } else {
      const customerId = value.startsWith("customer:")
        ? value.slice(9)
        : undefined;
      const customer = customers.find((c) => c.id === customerId);
      setContext(customerId ? { customerId } : {});
      setLabel(
        customer
          ? `${customer.name} · ${customer.site || customer.email || "No contact details"} · ${customer.id.slice(-6)}`
          : "Business-wide",
      );
    }
  }
  return (
    <section className="panel learning-panel">
      <h2>What Margaret remembers</h2>
      <label>
        Working with
        <select value={scope} onChange={(e) => selectScope(e.target.value)}>
          <option value="business">Business-wide</option>
          <optgroup label="Customers">
            {customers.map((c) => (
              <option key={c.id} value={"customer:" + c.id}>
                {c.name} · {c.site || c.email || c.id.slice(0, 8)} ·{" "}
                {c.id.slice(-6)}
              </option>
            ))}
          </optgroup>
          <optgroup label="Jobs">
            {jobs.map((j) => (
              <option key={j.id} value={"job:" + j.id}>
                {j.customer} · {j.title}
              </option>
            ))}
          </optgroup>
        </select>
      </label>
      {error && <p role="alert">{error}</p>}
      <ScopedLearning
        key={JSON.stringify(context)}
        context={context}
        label={label}
        owner={owner}
      />
    </section>
  );
}
function ScopedLearning({
  context,
  label,
  owner,
}: {
  context: LearningContext;
  label: string;
  owner: boolean;
}) {
  const [memories, setMemories] = useState<
    z.infer<typeof memoriesSchema>["memories"]
  >([]);
  const [settings, setSettings] = useState<z.infer<typeof settingsSchema>>();
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [editing, setEditing] = useState("");
  const [sources, setSources] = useState<{ id: string; body: string }[]>([]);
  const [retry] = useState(createRetryableRequest);
  const refresh = async () => {
    if (!owner) {
      return;
    }
    const values = await Promise.all([
      api("/learning/memories" + query(context)),
      api("/learning/settings"),
    ]);
    setMemories(memoriesSchema.parse(values[0]).memories);
    setSettings(settingsSchema.parse(values[1]));
  };
  useEffect(() => {
    let live = true;
    if (owner) {
      Promise.all([
        api("/learning/memories" + query(context)),
        api("/learning/settings"),
      ])
        .then((values) => {
          if (live) {
            setMemories(memoriesSchema.parse(values[0]).memories);
            setSettings(settingsSchema.parse(values[1]));
          }
        })
        .catch(() => {
          if (live) {
            setError("Memories could not be loaded.");
          }
        });
    }
    return () => {
      live = false;
    };
  }, [context, owner]);
  async function run(action: () => Promise<void>) {
    setBusy(true);
    setError("");
    try {
      await action();
      await refresh();
    } catch (e) {
      setError(
        e instanceof Error ? e.message : "Could not finish this request.",
      );
    } finally {
      setBusy(false);
    }
  }
  return (
    <>
      <p>
        <strong>{label}</strong>
        {context.customerId || context.jobId
          ? " · Memories stay with this customer or job."
          : " · General business preferences only."}
      </p>
      {error && <p role="alert">{error}</p>}
      {owner && settings && (
        <section>
          <h3>Learning</h3>
          <p>
            Chats and call transcripts stay until you delete them. Deleting a
            conversation keeps learned memories unless you choose to remove them
            too.
          </p>
          <p>
            {settings.used} of {settings.cap} learning attempts used this month
            {settings.available
              ? "."
              : ". Automatic learning is not connected on this server."}
          </p>
          {settings.mode === "review" && (
            <p className="muted">
              New suggestions require review while pilot evaluation runs.
            </p>
          )}
          <button
            disabled={busy}
            onClick={() => {
              run(async () => {
                await api("/learning/settings", "PATCH", {
                  generation: settings.generation,
                  enabled: !settings.enabled,
                });
              }).catch(() => setError("Could not change learning."));
            }}
          >
            {settings.enabled ? "Pause learning" : "Enable learning"}
          </button>
        </section>
      )}
      {owner && (
        <>
          <h3>Memories</h3>
          {!memories.length && (
            <p className="muted">Nothing saved for {label} yet.</p>
          )}
          {memories.map((m) => (
            <div className="memory" key={m.id}>
              <div>
                <small>
                  {m.status === "review"
                    ? "Needs review"
                    : m.status === "confirmed"
                      ? "Confirmed"
                      : "Learned"}{" "}
                  · {m.evidence_count} supporting interactions
                </small>
                <p>{m.body}</p>
                {editing === m.id && (
                  <form
                    onSubmit={(e) => {
                      e.preventDefault();
                      const body = String(
                        new FormData(e.currentTarget).get("body"),
                      );
                      run(async () => {
                        await api("/learning/memories/" + m.id, "PATCH", {
                          version: m.version,
                          action: "edit",
                          body,
                        });
                        setEditing("");
                      }).catch(() =>
                        setError("Could not save the correction."),
                      );
                    }}
                  >
                    <label>
                      Correct memory
                      <textarea
                        name="body"
                        defaultValue={m.body}
                        required
                        maxLength={2000}
                      />
                    </label>
                    <button disabled={busy}>Save correction</button>
                  </form>
                )}
                <div className="learning-actions">
                  {m.status === "review" && (
                    <button
                      disabled={busy}
                      onClick={() => {
                        run(async () => {
                          await api("/learning/memories/" + m.id, "PATCH", {
                            version: m.version,
                            action: "confirm",
                          });
                        }).catch(() => setError("Could not confirm memory."));
                      }}
                    >
                      {m.source === "legacy_review"
                        ? "Confirm as business-wide"
                        : "Confirm"}
                    </button>
                  )}
                  <button
                    disabled={busy}
                    onClick={() => setEditing(editing === m.id ? "" : m.id)}
                  >
                    Edit
                  </button>
                  <button
                    disabled={busy}
                    onClick={() => {
                      run(async () => {
                        setSources(
                          z
                            .array(
                              z.object({ id: z.string(), body: z.string() }),
                            )
                            .parse(
                              await api(
                                "/learning/memories/" + m.id + "/sources",
                              ),
                            ),
                        );
                      }).catch(() => setError("Could not load sources."));
                    }}
                  >
                    Why remembered?
                  </button>
                  <button
                    disabled={busy}
                    onClick={() => {
                      run(async () => {
                        await api("/memories/" + m.id, "DELETE");
                        setSources([]);
                      }).catch(() => setError("Could not forget memory."));
                    }}
                  >
                    {m.status === "review" ? "Reject" : "Forget"}
                  </button>
                </div>
              </div>
            </div>
          ))}
          {sources.map((s) => (
            <blockquote key={s.id}>{s.body}</blockquote>
          ))}
          <form
            onSubmit={(e) => {
              e.preventDefault();
              const form = e.currentTarget;
              const data = new FormData(form);
              run(async () => {
                await api("/memories", "POST", {
                  body: data.get("body"),
                  kind: data.get("kind"),
                  confirmed: true,
                  context,
                });
                form.reset();
              }).catch(() => setError("Could not save memory."));
            }}
          >
            <label>
              Remember this
              <textarea
                name="body"
                required
                maxLength={2000}
                placeholder="A preference for this scope"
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
        </>
      )}
      <ConversationPanel
        context={context}
        label={label}
        owner={owner}
        retry={retry}
      />
    </>
  );
}
