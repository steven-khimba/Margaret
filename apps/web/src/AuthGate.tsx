import { useCallback, useEffect, useState, type ReactNode } from "react";
import { z } from "zod";
import { api, authRequest } from "./client";
import { SignIn } from "./SignIn";
const userSchema = z
  .object({ user: z.object({ id: z.string(), email: z.string() }) })
  .nullable();
const businessesSchema = z.array(
  z.object({ id: z.string(), name: z.string() }),
);
export function AuthGate({ children }: { children: ReactNode }) {
  const [user, setUser] = useState<z.infer<typeof userSchema>>(null);
  const [loading, setLoading] = useState(true);
  const [ready, setReady] = useState(false);
  const [businesses, setBusinesses] = useState<z.infer<
    typeof businessesSchema
  > | null>(null);
  const [error, setError] = useState("");
  const refresh = useCallback(async () => {
    setError("");
    setReady(false);
    try {
      const session = userSchema.parse(await authRequest("/session"));
      setUser(session);
      if (session) {
        if (new URLSearchParams(location.search).get("native") === "1") {
          return;
        }
        const rows = businessesSchema.parse(await api("/businesses"));
        setBusinesses(rows);
        const saved = localStorage.getItem("margaret.business");
        const selected =
          rows.find((row) => row.id === saved) ||
          (rows.length === 1 ? rows[0] : undefined);
        if (selected) {
          localStorage.setItem("margaret.business", selected.id);
          setReady(true);
        }
      }
    } catch (e) {
      setError(
        e instanceof Error ? e.message : "Could not open your workspace.",
      );
    } finally {
      setLoading(false);
    }
  }, []);
  useEffect(() => {
    refresh().catch(() => setError("Could not open your workspace."));
    const expired = () => {
      setUser(null);
      setReady(false);
      setBusinesses(null);
      localStorage.removeItem("margaret.business");
    };
    window.addEventListener("margaret:unauthorized", expired);
    return () => window.removeEventListener("margaret:unauthorized", expired);
  }, [refresh]);
  async function signOut() {
    try {
      await authRequest("/sign-out", "POST", {});
      localStorage.removeItem("margaret.business");
      setUser(null);
      setReady(false);
      setBusinesses(null);
    } catch {
      setError("Could not sign out. Please try again.");
    }
  }
  if (loading) {
    return (
      <div className="auth-screen" role="status">
        Opening Margaret…
      </div>
    );
  }
  if (!user) {
    return (
      <>
        <SignIn onSignedIn={refresh} />
        {error && (
          <p className="auth-error" role="alert">
            {error}
          </p>
        )}
      </>
    );
  }
  const params = new URLSearchParams(location.search);
  if (params.get("native") === "1") {
    return (
      <div className="auth-screen">
        <h1>Margaret.</h1>
        <button
          onClick={() => {
            void authRequest("/native/complete", "POST", {
              state: params.get("state"),
              challenge: params.get("challenge"),
            })
              .then((result) => {
                const response = z
                  .object({
                    url: z.string().startsWith("ie.margaret.app://auth?"),
                  })
                  .parse(result);
                location.assign(response.url);
              })
              .catch(() =>
                setError("Could not return to the app. Start sign-in again."),
              );
          }}
        >
          Continue to Margaret
        </button>
        {error && <p role="alert">{error}</p>}
      </div>
    );
  }
  if (ready) {
    return (
      <>
        {children}
        <button
          className="signout"
          onClick={() =>
            void signOut().catch(() =>
              setError("Could not sign out. Please try again."),
            )
          }
        >
          Sign out
        </button>
        {error && <p role="alert">{error}</p>}
      </>
    );
  }
  return (
    <div className="auth-screen">
      <h1>Your business</h1>
      {error && <p role="alert">{error}</p>}
      {businesses?.length
        ? businesses.map((b) => (
            <button
              key={b.id}
              onClick={() => {
                localStorage.setItem("margaret.business", b.id);
                setReady(true);
              }}
            >
              {b.name}
            </button>
          ))
        : businesses && (
            <form
              onSubmit={(e) => {
                e.preventDefault();
                const data = Object.fromEntries(new FormData(e.currentTarget));
                void api("/businesses", "POST", data)
                  .then((result) => {
                    const b = z.object({ id: z.string() }).parse(result);
                    localStorage.setItem("margaret.business", b.id);
                    setReady(true);
                  })
                  .catch(() =>
                    setError("Could not create your workspace. Try again."),
                  );
              }}
            >
              <label>
                Business name
                <input name="name" required maxLength={160} />
              </label>
              <label>
                Country
                <select name="country">
                  <option value="IE">Ireland · EUR</option>
                  <option value="GB">United Kingdom · GBP</option>
                </select>
              </label>
              <button>Create workspace</button>
            </form>
          )}
      <button
        onClick={() =>
          void refresh().catch(() => setError("Could not open your workspace."))
        }
      >
        Retry
      </button>
      <button
        onClick={() =>
          void signOut().catch(() =>
            setError("Could not sign out. Please try again."),
          )
        }
      >
        Sign out
      </button>
    </div>
  );
}
