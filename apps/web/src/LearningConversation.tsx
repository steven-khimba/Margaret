import { useState, useEffect } from "react";
import { z } from "zod";
import { api, type createRetryableRequest } from "./client";
import type { LearningContext } from "../../../packages/domain/src/learning";
const chatsSchema = z.array(
  z.object({
    id: z.string(),
    channel: z.string(),
    complete: z.number(),
    historical: z.number().default(0),
    version: z.number(),
  }),
);
const chatSchema = z.object({
  id: z.string(),
  version: z.number(),
  excluded: z.number(),
  historical: z.number().default(0),
  channel: z.string().default("text"),
  items: z.array(
    z.object({ id: z.string(), speaker: z.string(), body: z.string() }),
  ),
});
const replySchema = z.object({ text: z.string(), conversationId: z.string() });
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
export function ConversationPanel({
  context,
  label,
  owner,
  retry,
}: {
  context: LearningContext;
  label: string;
  owner: boolean;
  retry: ReturnType<typeof createRetryableRequest>;
}) {
  const [chats, setChats] = useState<z.infer<typeof chatsSchema>>([]);
  const [chat, setChat] = useState<z.infer<typeof chatSchema>>();
  const [excluded, setExcluded] = useState(false);
  const [remove, setRemove] = useState(false);
  const [text, setText] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [draft, setDraft] = useState("");
  const [draftContext, setDraftContext] = useState<{
    customerId: string | null;
    contextVersion: number;
  }>();
  const [kind, setKind] = useState("customer_reply");
  const [offset, setOffset] = useState(0);
  async function reload(page = offset) {
    setChats(
      chatsSchema.parse(
        await api("/conversations" + query(context) + "&offset=" + page),
      ),
    );
  }
  useEffect(() => {
    let live = true;
    api("/conversations" + query(context))
      .then((value) => {
        if (live) {
          setChats(chatsSchema.parse(value));
        }
      })
      .catch(() => {
        if (live) {
          setError("History could not be loaded.");
        }
      });
    return () => {
      live = false;
    };
  }, [context]);
  async function run(action: () => Promise<void>) {
    setBusy(true);
    setError("");
    try {
      await action();
      await reload();
    } catch (e) {
      setError(
        e instanceof Error ? e.message : "Could not finish the request.",
      );
    } finally {
      setBusy(false);
    }
  }
  return (
    <section>
      <h3>Talk it through · {label}</h3>
      {error && <p role="alert">{error}</p>}
      <>
        <label>
          Conversation
          <select
            disabled={busy}
            value={chat?.id ?? ""}
            onChange={(e) => {
              const selected = e.target.value;
              setChat(undefined);
              setDraft("");
              if (selected) {
                run(async () => {
                  setChat(
                    chatSchema.parse(await api("/conversations/" + selected)),
                  );
                }).catch(() => setError("Could not open conversation."));
              }
            }}
          >
            <option value="">New conversation</option>
            {chats.map((c) => (
              <option key={c.id} value={c.id}>
                {c.channel} · {c.id.slice(0, 8)}
                {c.historical ? " · historical" : ""}
                {c.complete ? "" : " · incomplete"}
              </option>
            ))}
          </select>
        </label>
        <div className="learning-actions">
          <button
            disabled={busy || offset === 0}
            onClick={() => {
              const next = Math.max(0, offset - 50);
              setOffset(next);
              run(() => reload(next)).catch(() =>
                setError("Could not load history."),
              );
            }}
          >
            Newer
          </button>
          <button
            disabled={busy || chats.length < 50}
            onClick={() => {
              const next = offset + 50;
              setOffset(next);
              run(() => reload(next)).catch(() =>
                setError("Could not load history."),
              );
            }}
          >
            Older
          </button>
        </div>
      </>
      {chat?.historical === 1 && (
        <p className="muted">
          Historical conversation · read-only. Start a new conversation to
          continue.
        </p>
      )}
      {chat?.items.map((item) => (
        <div key={item.id}>
          <strong>{item.speaker === "owner" ? "You" : "Margaret"}</strong>
          <p>{item.body}</p>
        </div>
      ))}
      <form
        onSubmit={(e) => {
          e.preventDefault();
          run(async () => {
            const result = await retry(
              "/assistant",
              {
                message: text,
                context,
                ...(chat ? { conversationId: chat.id } : {}),
                excludeLearning: excluded,
              },
              (value) => replySchema.parse(value),
            );
            setChat(
              chatSchema.parse(
                await api("/conversations/" + result.conversationId),
              ),
            );
            setText("");
          }).catch(() => setError("Could not send this message."));
        }}
      >
        <label>
          Your message
          <textarea
            required
            maxLength={4000}
            value={text}
            onChange={(e) => setText(e.target.value)}
          />
        </label>
        <label>
          <input
            type="checkbox"
            checked={excluded || !!chat?.excluded}
            disabled={!!chat?.excluded}
            onChange={(e) => setExcluded(e.target.checked)}
          />{" "}
          Don’t learn from this conversation
        </label>
        <button
          disabled={
            busy ||
            chat?.historical === 1 ||
            (chat?.id !== undefined &&
              chats.find((c) => c.id === chat.id)?.channel === "voice")
          }
        >
          Ask Margaret
        </button>
        <button
          type="button"
          disabled={
            busy ||
            !text.trim() ||
            chat?.historical === 1 ||
            chat?.channel === "voice"
          }
          onClick={() => {
            run(async () => {
              const result = await retry(
                "/drafts",
                { context, kind, instruction: text },
                (value) =>
                  z
                    .object({
                      text: z.string(),
                      context: z.object({
                        customerId: z.string().nullable(),
                        contextVersion: z.number(),
                      }),
                    })
                    .parse(value),
              );
              setDraft(result.text);
              setDraftContext(result.context);
            }).catch(() => setError("Could not prepare draft."));
          }}
        >
          Prepare draft
        </button>
        <label>
          Draft type
          <select value={kind} onChange={(e) => setKind(e.target.value)}>
            <option value="customer_reply">Customer reply</option>
            <option value="planning_note">Planning note</option>
            <option value="quote_description">Quote description</option>
          </select>
        </label>
      </form>
      {draft && (
        <>
          <label>
            Suggested wording · {label}
            <textarea
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
            />
          </label>
          {context.jobId && draftContext && (
            <button
              disabled={busy}
              onClick={() => {
                run(async () => {
                  await retry(
                    "/jobs/" + context.jobId + "/notes",
                    {
                      text: draft,
                      excludeLearning: true,
                      customerId: draftContext.customerId,
                      contextVersion: draftContext.contextVersion,
                    },
                    (value) =>
                      z
                        .object({ id: z.string(), body: z.string() })
                        .parse(value),
                  );
                  setDraft((current) => (current === draft ? "" : current));
                }).catch(() => setError("Could not save note."));
              }}
            >
              Save as job note
            </button>
          )}
          <p className="muted">
            Review before using. Nothing has been sent or approved.
          </p>
        </>
      )}
      {chat && (
        <>
          {owner && (
            <label>
              <input
                type="checkbox"
                checked={remove}
                onChange={(e) => setRemove(e.target.checked)}
              />{" "}
              Also remove automatically learned memories from this conversation
            </label>
          )}
          <button
            disabled={busy}
            onClick={() => {
              run(async () => {
                await api("/conversations/" + chat.id, "DELETE", {
                  version: chat.version,
                  removeMemories: remove,
                });
                setChat(undefined);
                setDraft("");
              }).catch(() => setError("Could not delete conversation."));
            }}
          >
            Delete conversation
          </button>
        </>
      )}
    </section>
  );
}
