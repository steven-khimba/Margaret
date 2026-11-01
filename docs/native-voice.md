# Native calling

## Current state

TestFlight build 11 makes **Call Margaret** the primary home action. Calls use native WebRTC media and a SwiftUI call screen, microphone permission, mute, speaker routing and End call. There is no authentication browser in the calling path. The existing Margaret Internal group has access to build 11.

On 1 November 2026 the user explicitly replaced the earlier **Leave it uncreated** decision with **Create key and run voice test**. The restricted **Margaret voice server** key was created in Personal / Default project with Live and Responses read/write, all other permissions off, and expiry **1 December 2026**. It is stored in an ignored file with mode 0600 and was initially used by local test servers. No key was added to the iPhone, tracked files or chat. It is now installed as the server-only Cloudflare secret for the native voice release, and the matching API has voice enabled. Automatic learning and text generation remain disabled. Rotate the key before expiry.

Two actual OpenAI audio tests succeeded with synthetic speech and isolated databases: a primary WebSocket call and a WebRTC call using the production call coordinator. Both prepared **Paint the garden gate / Test Customer / Test Cottage** and committed a sample enquiry through the confirmed-save handler. The WebSocket test replayed the save and verified one job, one tenant and no duplicate. The WebRTC test confirmed connected media, an open data channel, received audio packets, no provider errors and server hangup. These tests do not establish an iPhone microphone, Bluetooth/earpiece routing or physical-device acceptance. Their databases were ephemeral; no real customer workspace was changed.

## Job creation by voice

The server configures one strict Responses function, `prepare_job`, for customer, title, site and trade. Missing customer/title must be requested rather than invented. Retrieved records are data, never permission to act. Parallel tool calls are disabled. No sending, scheduling, approvals or invoicing tools exist.

The native client accepts completed `response.output_item.done` function items, validates the tool name and arguments, and opens **Review job**. A spoken request prepares details; the **Save job** tap confirms the exact displayed content. Closing the review cancels an unattempted save. An uncertain save is reported as unknown rather than falsely cancelled. No routine job-saved banner is added.

`POST /api/voice/jobs` requires authenticated office membership, an operation UUID, `confirmed:true` and validated job details. The job, audit entry and replay result commit in one tenant-scoped transaction. Repeating an operation with the same caller and details returns the original job; changed details or caller are rejected. The native review retains its operation across failed HTTP replies. It returns a function result only after the server confirms the save, then resumes Responses. The home reloads jobs after the call closes.

## Connection and bounds

The app checks authenticated `GET /api/voice` before requesting microphone access. `POST /api/voice/sessions` resolves membership and starts OpenAI using server-owned settings and bounded business context. Only the operation, SDP answer and expiry reach the app. The model is `gpt-live-1`, voice `willow`, with Responses delegation defaulting to `gpt-6.1-sol` and a 700-token output limit. Recording storage is not requested (`store:false`); this setting is not a general provider-retention guarantee.

The private EU business Durable Object persists call reservations. One call can be open per business, at most ten starts per UTC month, with a ten-minute deadline. Repeated starts are deduplicated; ambiguous provider creation is never automatically repeated. Late cancelled calls are hung up. Persisted alarms reconcile expiry and uncertain hangup. Native End call closes the microphone before remote cleanup. Credentials are captured at call start so cleanup cannot use a different account after sign-out.

The data channel permits session close, function result submission and Responses continuation. Server event selectors expose session status, errors and completed function items; the client cannot change model settings or instructions. Backgrounding the app or an audio interruption ends the call. CallKit and background calling remain separate work.

## Verification evidence

- `artifacts/voice/live-job-test.json`: real provider WebSocket audio, saved job, idempotent replay and final usage (20 seconds).
- `artifacts/voice/live-webrtc-job-test.json`: real WebRTC session, production coordinator, sample job, received audio packets and confirmed hangup.
- `artifacts/voice/live-job-verification.json`: current local checks and their limits. The earlier `verification.json` records the previous fixture-only run and is superseded for current key/provider status.
- `.taste-skill/voice-first/job-review/`: actual simulator renders for review, saving and error states in light/dark and maximum accessibility text. Connected media is a fixture in simulator visual tests.

The earlier local source passed the complete check and browser/native journeys. During this task, concurrent learning-feature changes were being added to the shared checkout. The final recorded whole-repository check passed 102 tests and 65 guard assertions; eight browser journeys, 29 native tests, native lint and the Worker dry run also passed. Read the latest receipt for the exact runs; physical-device acceptance remains outstanding. The follow-up build 11 release deploys the matching Worker and uploads the native build; see [TestFlight status](ios-testflight.md) for distribution evidence.

API implementation follows [OpenAI WebRTC](https://developers.openai.com/api/docs/guides/voice-webrtc), [Live WebSockets](https://developers.openai.com/api/docs/guides/voice-websockets?api=live), [Responses delegation](https://developers.openai.com/api/docs/guides/live-delegation) and [session creation](https://developers.openai.com/api/reference/resources/live/methods/create). The native dependency [stasel/WebRTC](https://github.com/stasel/WebRTC) is pinned to 156.0.0, revision `3cc466ea040e5dcd1344697bf211dc4c079d1a0c`, checksum `43c2a6f7a650185bbc911d7605a979589671886e8fc0ac283f54fdf3f511dc46`.
