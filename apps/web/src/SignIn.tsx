import { useState } from "react";
import { z } from "zod";
import { authRequest } from "./client";
export function SignIn({ onSignedIn }: { onSignedIn: () => Promise<void> }) {
  const [email, setEmail] = useState("");
  const [code, setCode] = useState("");
  const [sent, setSent] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  function run(action: () => Promise<void>) {
    setBusy(true);
    setError("");
    Promise.resolve()
      .then(action)
      .finally(() => setBusy(false))
      .catch((error: unknown) => {
        setError(
          error instanceof Error
            ? error.message
            : "Sign-in could not be completed.",
        );
      });
  }
  return (
    <div className="auth-screen">
      <h1>Margaret.</h1>
      <p>Sign in to your workspace.</p>
      <div className="signin-options">
        {(
          [
            ["apple", "Apple"],
            ["google", "Google"],
            ["microsoft", "Microsoft"],
          ] as const
        ).map(([provider, name]) => (
          <button
            key={provider}
            disabled={busy}
            onClick={() =>
              run(async () => {
                const callback = new URL(location.href);
                callback.searchParams.delete("signin");
                callback.searchParams.delete("error");
                callback.searchParams.delete("error_description");
                const errorCallback = new URL(callback);
                errorCallback.searchParams.set("signin", "failed");
                const result = z.object({ url: z.string().url() }).parse(
                  await authRequest("/sign-in/social", "POST", {
                    provider,
                    callbackURL: callback.href,
                    errorCallbackURL: errorCallback.href,
                  }),
                );
                location.assign(result.url);
              })
            }
          >
            Continue with {name}
          </button>
        ))}
      </div>
      <form
        onSubmit={(e) => {
          e.preventDefault();
          run(async () => {
            if (sent) {
              await authRequest("/sign-in/email-otp", "POST", {
                email,
                otp: code,
              });
              await onSignedIn();
            } else {
              await authRequest("/email-otp/send-verification-otp", "POST", {
                email,
                type: "sign-in",
              });
              setSent(true);
            }
          });
        }}
      >
        <label>
          Email
          <input
            type="email"
            autoComplete="email"
            value={email}
            required
            disabled={sent || busy}
            onChange={(e) => setEmail(e.target.value)}
          />
        </label>
        {sent && (
          <label>
            Sign-in code
            <input
              inputMode="numeric"
              autoComplete="one-time-code"
              pattern="[0-9]{6}"
              minLength={6}
              maxLength={6}
              value={code}
              required
              onChange={(e) => setCode(e.target.value)}
            />
          </label>
        )}
        <button className="primary" disabled={busy}>
          {busy ? "Please wait…" : sent ? "Sign in" : "Email me a code"}
        </button>
        {sent && (
          <>
            <p>
              Check your email for a six-digit code. It expires in five minutes.
            </p>
            <button
              type="button"
              disabled={busy}
              onClick={() => {
                setSent(false);
                setCode("");
              }}
            >
              Use another email or resend
            </button>
          </>
        )}
      </form>
      {(error || new URLSearchParams(location.search).has("signin")) && (
        <p role="alert">
          {error || "Sign-in could not be completed. Try again."}
        </p>
      )}
    </div>
  );
}
