# Cloudflare voice transcript retention

New non-excluded owner calls now retain caller and assistant transcript fragments in the business's private SQLite Durable Object, independently of the business learning setting. Fragments preserve speaker, provider event identity and timing. Existing authenticated history, export and deletion routes apply. Explicitly excluded and non-owner calls remain excluded from capture. Earlier uncaptured calls cannot be recovered.

The production Worker sets `RETAIN_VOICE_TRANSCRIPTS=true`; `ENABLE_LEARNING=false` and `LEARNING_MODE=shadow` remain unchanged. No training dataset is submitted, automatic learning is not enabled, and raw audio is not retained. Future training preparation must respect speaker roles, completion status, customer/business scope, exclusions and deletion requests.

A real provider test exposed an existing ten-second capture cutoff: the WebSocket upgrade retained its fetch abort deadline. The deadline is now cleared after the handshake. A stalled handshake still times out. The regression test rejects the previous implementation and confirms transcript events and finalisation continue after thirty seconds on the controlled test clock. Missing or interrupted coverage remains incomplete.

## Release and verification

The deployment is restricted to these retention changes. Base commit `5cc02d0` was compared with the previously deployed Worker `86daa021-fa3d-4376-8aa7-22afa1cfa76d`; the bundles matched after normalizing build-machine dependency paths. Other pending document, call-ending, note and native changes in the shared checkout were not published by this release.

Final source commit: `7aae0ea6dd606cce581bc7c462f7c5981034ac2e` on `codex/retain-voice-transcripts-20261102`.

Final Cloudflare Worker: `066202c1-826a-4a6b-b0ca-013506bc9fb1`, serving [the private application](https://margaret-api.stevenkearney.workers.dev). No database migration or web asset change was required. The source and tests were also applied to the shared working tree without replacing its other changes.

- Local: `npm run check` passed 217 tests in 49 files, 65 architecture guard assertions, types, contracts, formatting, builds and artifact checks. Fourteen browser journeys passed; the audit found zero vulnerabilities and the Worker dry run passed.
- Local Cloudflare runtime with a mocked provider: both speakers, duplicate handling, confirmed completion, paused learning with zero sources/jobs, persistence after object eviction, exclusion, tenant access and deletion passed against private SQLite.
- Live Cloudflare and real provider: a synthetic WebRTC call saved 22 fragments, comprising 15 caller and 7 assistant fragments. The full synthetic request and requested reply were present; the last fragment ended at 14,400 ms, beyond the old timeout. The server received finalisation and marked the conversation complete. Business learning remained disabled before and after. All four synthetic test conversations were deleted after verification; receipts contain metadata only.
- Live web: private application TLS/render and unauthenticated API denial passed. Public marketing TLS/render, calculator, pilot status and API denial passed without page errors.

This release does not claim physical-device verification or publish an iOS build. The [deployment receipt](../../artifacts/reviews/transcript-retention-2026-11-02/deployment.json) and [successful live-call receipt](../../artifacts/reviews/transcript-retention-2026-11-02/live-smoke.json) distinguish deployed evidence from local fixtures. Earlier failed live-test receipts document the timeout reproduction and are not acceptance results for the final version.
