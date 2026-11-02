# Call ending and automatic document drafts

Requested behavior: after a clear goodbye, Margaret ends the call and the app acknowledges it. A complete estimate, quotation or invoice saves as a draft and opens its PDF without a save approval.

## Recent call history

Read-only Cloudflare access found voice conversations started at **21:59:12** and **22:05:43 UTC on 2 November 2026**. Both have `excluded=true`, `complete=false` and **zero transcript fragments**. Their actual goodbye exchange cannot be recovered from these records. No customer content, session credentials or provider keys are included in the [history receipt](../../artifacts/reviews/voice-goodbye-drafts-2026-11-02/history-check.json).

`BusinessWorkspace` attaches transcript collection only for non-excluded conversations. This change does not enable transcript capture or add conversation content to routine logs.

## Implementation

- Capable clients advertise `endCall` and `automaticDocumentDrafts`. Older clients retain their existing tool behavior; capability changes are included in the call's idempotency hash.
- The `end_call` tool is offered to the model with explicit instructions to finish a brief goodbye first and use only a clear live-caller request. It is not triggered by transcript keyword matching, silence or quoted text. Native decoding accepts only a completed, valid function item. The existing teardown stops local audio and invokes the authenticated provider hang-up route once.
- The app displays **Margaret ended the call** with a Done action. A displayed saved PDF remains available if Margaret ends the call while it is open. This is an in-app call state, not an iOS Phone/CallKit history entry.
- `prepare_document` now saves complete drafts automatically for the pinned job and opens the existing draft-PDF endpoint. A missing job selection or missing quantity/price opens the appropriate input UI. Customer names cannot choose identity. Business VAT settings and deterministic server arithmetic remain authoritative.
- A save retry reuses the exact operation and payload. A PDF failure after confirmed persistence retries only the PDF. Saving and viewing a draft do not approve, issue or send the document. The existing exact-content commercial approval remains separate.

[OpenAI session documentation](https://developers.openai.com/api/docs/guides/live-conversations) describes hang-up and session finalization. GPT-Live has no output-audio-done event for this WebRTC flow; the prompt orders the spoken goodbye before delegation. Actual audible goodbye timing still requires a live device call.

## Native visual review

The existing `MargaretTheme` and `MargaretComponents` take precedence over the design skill's desktop directions. The generated brief is under `.taste-skill/voice-drafts`. The document itself is the main visual; the call's final state has one action. No new screen-local colors, gradients or UI framework were introduced.

Actual simulator-host renderings cover automatic-save loading, disabled controls, job choice, missing-price editing and focused keyboard layout, PDF display, uncertain-save retry, PDF-only retry and assistant-ended calls in light/dark and regular/maximum accessibility text. The review shortened the save header, corrected the error-state title, removed inactive audio controls from the ended screen and waited for PDFKit rendering before reviewing the dark PDF. Screenshot artifacts are in [the review folder](../../artifacts/reviews/voice-goodbye-drafts-2026-11-02).

## Verification and release boundary

The frozen checkout passed `npm run check` with **224 tests in 51 files and 65 guard assertions**, then **15 browser journeys**. Local native verification passed **28 regression tests and six visual tests**; SwiftLint passed. The dependency audit found zero vulnerabilities and the Worker dry run passed. Exact evidence and source hashes are recorded in [verification.json](../../artifacts/reviews/voice-goodbye-drafts-2026-11-02/verification.json). Repository validation runs from `/tmp/margaret-goodbye-verified` because a concurrent notes task is changing this checkout and simultaneous guard probes interfere. Only completed checks are recorded as passed. Native builds and tests run locally.

No API deployment, archive upload or TestFlight release was performed for this change. Provider conversation behavior and physical-iPhone audio have not been tested with this implementation.
