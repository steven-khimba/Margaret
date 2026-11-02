# Native calling

## Pilot calling allowance

`VOICE_MONTHLY_START_CAP` sets the maximum provider-start attempts per business per UTC calendar month. The production pilot uses **100** attempts to support device testing; an omitted or invalid setting falls back to **10**. Accepted values are integers from 1 to 1000.

Every new attempt reserves one start before contacting the provider, including attempts that later fail or have an unknown outcome. Replaying the same operation does not reserve another start. Usage persists across app restarts and Worker deployments, and resets when the UTC month changes. Increasing the configured cap preserves the recorded count and immediately permits attempts up to the new limit. The ten-minute deadline, single open call per business, authentication and unknown-outcome handling are unchanged. This server setting takes effect without a TestFlight update.

Deployed on 2 November 2026 as Worker `86daa021-fa3d-4376-8aa7-22afa1cfa76d`, with the live cap verified at 100. Completed start and hangup requests now clear their timeout timers; stalled requests retain their 25-second/15-second deadlines and unknown-outcome handling. All 213 repository tests, 65 guard checks, 14 browser journeys, audit and Worker dry run passed. Local workerd tests cover business isolation and persistence after eviction with mocked provider success/failure. Live HTTPS, configuration, rendered sign-in, asset matching and anonymous API denial passed; a physical-device call remains user testing. See the [deployment receipt](../artifacts/releases/cloudflare-voice-allowance-live.json).

## Startup-event correction — build 15, distributed 2 November 2026

Build 14's complete `session.started` message exceeds the native decoder's former 16,384-byte cutoff: an isolated provider call with all current capabilities returned 20,122 bytes before customer context. The decoder silently discarded it, leaving the call connecting, the audio controls disabled and the once-only welcome unsent. Startup alone now allows a bounded 512 KiB configuration envelope; tool and transcript events retain their 16 KiB limit. Binary and malformed events remain rejected. The regression fixture uses the complete server configuration and is checked against the current configuration by the repository suite.

A second isolated real-provider WebRTC test, using synthetic silence and no production account or customer data, received the time-appropriate greeting transcript and nonzero decoded audio energy. The native regression takes the full startup message through `NativeVoiceTransport` and confirms the connected state, one welcome, and mute/speaker toggles in both directions. Speaker-on state is now visible as well as accessible. Build **0.1.0 (15)** is **Testing** in the existing **Margaret Internal** group, with testing notes **Saved**. Exact release source **be20c60** passed 105 native tests and all three CI jobs. See the [release receipt](../artifacts/releases/testflight-build-15.json). Physical iPhone microphone, earpiece, speaker and Bluetooth acceptance remain separate from simulator and browser-provider evidence.

## Direct-call flow — build 12, distributed 2 November 2026

The home **Call Margaret** button opens the call immediately and starts local ringback, with no customer-picker or **Start call** page. A job has its own **Call about this job** action; the call captures that job's customer ID and context version, and displays the pinned customer/job label. Home calls use business context without customer records.

After authentication, a native introduction requests microphone access, then camera access for taking pictures for jobs and quotes. Both permissions can be skipped; denied access has a Settings recovery action. A device-local receipt remembers completion, and **Your account → Camera and microphone** reopens setup. Calls read microphone authorization without prompting. Camera authorization does not add photo capture, attachment storage or upload endpoints in this change.

Ringback stops on cancellation, failure or the handoff to WebRTC. WebRTC owns its media audio-session activation and teardown; the application owns only the ringback playback lease. Customer memory policy and the server's fixed call context remain authoritative.

The first-run microphone/camera approval journey and the job-call/context/settings-sheet journey pass on the simulator. The native ringback-to-audio handshake test currently stalls inside the iOS 27 simulator's Core Audio driver; this failure remains in the test suite. Apple processing is complete; build 12 is **Testing** in the existing **Margaret Internal** group with one tester, and the testing notes are **Saved**. All source-commit GitHub CI jobs passed; the local iOS 27 simulator failure and physical-device limitation remain recorded. See the [verification receipt and screenshots](../.taste-skill/calling/verification.json).

## Released state

TestFlight build 12 makes **Call Margaret** the primary home action and opens directly with local ringing. Calls use native WebRTC media and a SwiftUI call screen, microphone permission, mute, speaker routing and End call. There is no authentication browser in the calling path. The existing Margaret Internal group has access to build 12.

On 1 November 2026 the user explicitly replaced the earlier **Leave it uncreated** decision with **Create key and run voice test**. The restricted **Margaret voice server** key was created in Personal / Default project with Live and Responses read/write, all other permissions off, and expiry **1 December 2026**. It is stored in an ignored file with mode 0600 and was initially used by local test servers. No key was added to the iPhone, tracked files or chat. It is now installed as the server-only Cloudflare secret for the native voice release, and the matching API has voice enabled. Automatic learning and text generation remain disabled. Rotate the key before expiry.

Two actual OpenAI audio tests succeeded with synthetic speech and isolated databases: a primary WebSocket call and a WebRTC call using the production call coordinator. Both prepared **Paint the garden gate / Test Customer / Test Cottage** and committed a sample enquiry through the confirmed-save handler. The WebSocket test replayed the save and verified one job, one tenant and no duplicate. The WebRTC test confirmed connected media, an open data channel, received audio packets, no provider errors and server hangup. These tests do not establish an iPhone microphone, Bluetooth/earpiece routing or physical-device acceptance. Their databases were ephemeral; no real customer workspace was changed.

## Job creation by voice

The server configures one strict Responses function, `prepare_job`, for customer, title, site and trade. Missing customer/title must be requested rather than invented. Retrieved records are data, never permission to act. Parallel tool calls are disabled. No sending, scheduling, approvals or invoicing tools exist.

The native client accepts completed `response.output_item.done` function items, validates the tool name and arguments, and opens **Review job**. A spoken request prepares details; the **Save job** tap confirms the exact displayed content. Closing the review cancels an unattempted save. An uncertain save is reported as unknown rather than falsely cancelled. No routine job-saved banner is added.

`POST /api/voice/jobs` requires authenticated office membership, an operation UUID, `confirmed:true` and validated job details. The job, audit entry and replay result commit in one tenant-scoped transaction. Repeating an operation with the same caller and details returns the original job; changed details or caller are rejected. The native review retains its operation across failed HTTP replies. It returns a function result only after the server confirms the save, then resumes Responses. The home reloads jobs after the call closes.

## Connection and bounds

The app checks authenticated `GET /api/voice` before creating the native media offer. Microphone and camera permission requests are part of sign-in/account setup; starting a call only reads existing microphone authorization. `POST /api/voice/sessions` resolves membership and starts OpenAI using server-owned settings and bounded business context. Only the operation, SDP answer and expiry reach the app. The model is `gpt-live-1`, voice `willow`, with Responses delegation defaulting to `gpt-6.1-sol` and a 700-token output limit. Recording storage is not requested (`store:false`); this setting is not a general provider-retention guarantee.

The private EU business Durable Object persists call reservations. One call can be open per business, at most ten starts per UTC month, with a ten-minute deadline. Repeated starts are deduplicated; ambiguous provider creation is never automatically repeated. Late cancelled calls are hung up. Persisted alarms reconcile expiry and uncertain hangup. Native End call closes the microphone before remote cleanup. Credentials are captured at call start so cleanup cannot use a different account after sign-out.

The data channel permits session close, function result submission and Responses continuation. Server event selectors expose session status, errors and completed function items; the client cannot change model settings or instructions. Backgrounding the app or an audio interruption ends the call. CallKit and background calling remain separate work.

## Verification evidence

- `artifacts/voice/live-job-test.json`: real provider WebSocket audio, saved job, idempotent replay and final usage (20 seconds).
- `artifacts/voice/live-webrtc-job-test.json`: real WebRTC session, production coordinator, sample job, received audio packets and confirmed hangup.
- `artifacts/voice/live-job-verification.json`: current local checks and their limits. The earlier `verification.json` records the previous fixture-only run and is superseded for current key/provider status.
- `.taste-skill/voice-first/job-review/`: actual simulator renders for review, saving and error states in light/dark and maximum accessibility text. Connected media is a fixture in simulator visual tests.

The earlier local source passed the complete check and browser/native journeys. During this task, concurrent learning-feature changes were being added to the shared checkout. The final recorded whole-repository check passed 102 tests and 65 guard assertions; eight browser journeys, 29 native tests, native lint and the Worker dry run also passed. Read the latest receipt for the exact runs; physical-device acceptance remains outstanding. The follow-up build 11 release deploys the matching Worker and uploads the native build; see [TestFlight status](ios-testflight.md) for distribution evidence.

API implementation follows [OpenAI WebRTC](https://developers.openai.com/api/docs/guides/voice-webrtc), [Live WebSockets](https://developers.openai.com/api/docs/guides/voice-websockets?api=live), [Responses delegation](https://developers.openai.com/api/docs/guides/live-delegation) and [session creation](https://developers.openai.com/api/reference/resources/live/methods/create). The native dependency [stasel/WebRTC](https://github.com/stasel/WebRTC) is pinned to 156.0.0, revision `3cc466ea040e5dcd1344697bf211dc4c079d1a0c`, checksum `43c2a6f7a650185bbc911d7605a979589671886e8fc0ac283f54fdf3f511dc46`.
