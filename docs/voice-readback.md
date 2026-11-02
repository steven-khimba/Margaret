# Voice read-back beneath the orb

Native callers advertise `codeCapture: true`. Older clients keep their existing tools and data-channel event allowlist. Deploy this API capability before distributing an iOS build that sends it; build 13 does not send it. The backend capability is deployed and included in TestFlight build 0.1.0 (14); see [release evidence](ios-testflight.md).

Margaret calls `begin_code_capture` before requesting an Eircode, telephone number, county, Dublin postal district or complex free-text detail. The caller can select a mode, start again or stop read-back from **Check a detail**. A manual mode takes precedence over a delayed automatic begin until its detail is checked. County and district menus offer fixed vocabulary, with generated Swift values checked against the domain source by `contracts:check`.

The existing Live audio stream supplies `session.input_transcript.delta`; no second microphone, Speech permission, separate transcription model or web view is used. Partial text is tentative. It is never treated as a complete or confirmed value just because seven characters have arrived. Eircodes accept spoken zero variants and phonetic letters; phone numbers preserve leading zeroes and never infer a country code. Counties include the 26 Republic of Ireland and six Northern Ireland counties. Eircodes apply to the Republic of Ireland; county and Dublin district vocabulary does not identify a customer, determine routing keys or prove an assigned address.

The app sends app-owned `session.instructions.append` content containing only a mode enum and a random capture token. It waits for that command's matching `session.instructions.appended` acknowledgement, then accepts caller transcript fragments only from the acknowledged audio timeline boundary onwards. Old acknowledgements, late fragments and duplicate events cannot populate a fresh capture. A missing acknowledgement shows a fallback after five seconds; the agent can still show a completed detail. Input, fragment counts, tool IDs and mode switches are bounded. Transcript text is not logged or persisted by this UI.

`show_readback` must echo the active capture token and kind. The app normalizes bounded input into an immutable native text card. If `confirmation_required` is true, the tool waits for **Confirm** or **Try again**. While waiting, later speech and tool calls cannot replace the value. Confirm returns that exact value once. Try again or manual override returns `needs_correction` and creates a new capture token. A read-back without required confirmation returns `readback_shown_unconfirmed`, never a confirmed status. A selected preset also requires a tap; its result is sent as user data, never interpolated into developer instructions.

Checking information does not save a job, update an address, send a message, identify a customer or grant commercial approval. Existing server-resolved business membership, call context and job review/write controls remain authoritative. All capture and pending confirmation state is scoped to one VoiceSession and cleared on local end, remote close, failure or background exit. Customer labels in tools are display data, not identity. Legacy address results correlate by tool ID and a correction clears the earlier address immediately.

Protocol references: [Live conversations](https://developers.openai.com/api/docs/guides/live-conversations), [Live primary WebSocket events](https://developers.openai.com/api/reference/resources/live/primary-websocket). Address vocabulary context: [Eircode FAQs](https://www.eircode.ie/faqs), [Tailte Eireann county boundaries](https://data.gov.ie/dataset/counties-national-statutory-boundaries-ungeneralised-20261), [PRONI county coverage](https://www.nidirect.gov.uk/articles/public-record-office-northern-ireland).

Verification covers real SwiftUI simulator rendering in light/dark and accessibility text, plus mocked transport/provider tests. Live speech recognition quality and provider acceptance of the new capability still require a real call after deployment. Simulator screenshots do not establish physical-device or live-provider acceptance.

## Local verification — 2 November 2026

- `npm run check`: 139 tests across 28 files, 65 guard assertions, contracts, types, formatting, architecture, builds and public-artifact checks passed.
- `npm run lint:native`: strict SwiftLint and Android lint passed.
- `npm run test:e2e`: all 10 browser journeys passed; pre-existing screenshot artifacts were restored byte for byte.
- Native scoped suite: 37 tests passed in `/tmp/margaret-capture-reviewed.xcresult`. The extended four-test `CallEircodeTests` suite then passed in `/tmp/margaret-capture-session.xcresult`, adding local/remote hangup routing and a no-write assertion. There are 38 distinct tests across these final scoped runs.
- The live capture visual test produced 112 simulator screenshots across light/dark and regular/accessibility text. Review covered partial and unclear speech, confirmation/retry, phone numbers, county/district selection, unavailable text, disabled controls and call end, including scrolled access to confirmation actions. The separate legacy Eircode/address visual suite also passed.
- Selected previews: `.taste-skill/call-eircode/capture-confirm-light.png`, `capture-confirm-dark.png`, `capture-partial.png`, `capture-accessibility.png`, `capture-unavailable.png` and `capture-text.png`.

These are local, simulator and mocked-provider results. That initial verification preceded deployment and distribution of build 14. Live speech acceptance remains unverified; see the release receipt for deployment and TestFlight evidence.

## Warm call opening

The call screen omits “AI voice assistant”, the “Ask Margaret” task hint and the app-exit sentence. Real connection status, selected job/customer context, the orb and audio controls remain visible.

The server chooses one brief, familiar greeting using Europe/Dublin time at the original call start: morning, afternoon, evening, or a neutral overnight welcome. It seeds that instruction in `session.input` as a developer message and returns the same instruction in `VoiceAnswer.welcome`. Retrying a start across a time-of-day boundary retains the original opening. The greeting contains no retrieved customer content.

The native client treats `welcome` as optional for compatibility with older responses, validates its size, then sends it once through `session.commentary.append` after `session.started`. Duplicate started events and audio-control changes do not replay it; ending the call before the queued callback suppresses it. The instruction asks Margaret to pause after her welcome, skip it if the caller speaks first, and avoid repeating it later. No extra microphone, recorded clip or speech provider is introduced.

This follows the official [GPT-Live greeting sequence](https://developers.openai.com/api/docs/guides/live-conversations#greet-before-the-caller-speaks). Sending or accepting the instruction does not prove spoken delivery; wording and interruption behaviour still need a real call after deployment. The local checks exercise the seeded instruction, Irish daylight-saving time, retry behaviour and native once-only lifecycle.

Call-opening verification: `npm run check` passed 141 tests across 29 files and 65 guard assertions; native lint and all 10 browser journeys passed. The 12-test native session/visual run passed in `/tmp/margaret-welcome-native2.xcresult`, producing 206 simulator attachments across calling, connected, muted, permission failure, read-back and review-sheet states in light/dark and accessibility text. Selected current call-screen previews are in `.taste-skill/call-welcome/`. These changes are now distributed as TestFlight build 0.1.0 (14).
