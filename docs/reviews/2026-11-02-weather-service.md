# Weather service release — 2 November 2026

The new atmospheric artwork was still local. TestFlight build 20 used the existing PNG endpoint and therefore continued showing the previous flat weather backgrounds. The atmospheric renderer is now deployed to the application Worker, retaining the existing version 1 response contract and 30-minute device cache. Reopen a job after its cached artwork expires to load the new image; no new TestFlight binary is needed.

Release source **3ac8b9c** was built from the build-20 release baseline in an isolated worktree. Main integration is **d169471**. Unrelated manual-save/PDF work and pending native symbol changes were excluded from this server release. Worker **abdaaa5b-c59d-4eb2-add8-460deeb0b5d5** receives 100% of traffic as of **19:20:01 UTC**. No schema, credentials or feature flags changed.

## Verification

- `npm run check`: 193 tests across 44 files, 65 guard assertions, lint, types, module boundaries and builds passed.
- `npm run test:e2e`: 11 browser journeys passed. Audit: zero vulnerabilities. Worker dry run passed.
- A production-entrypoint Miniflare/workerd regression verifies the existing native request at 480 × 960 pixels, 24 weather periods, PNG dimensions, authenticated response, anonymous denial and decoded-pixel equality with the Node renderer. The first test compared compressed PNG bytes, which legitimately differ between runtimes; the corrected test compares RGBA pixels instead.
- All 27 selected iOS tests passed locally: artwork (5), device cache (6), visual cases (16). The 152 exported simulator attachments cover light/dark, accessibility text, rain, sun, night and blended weather. Application sources and the Xcode build version remain identical to build 20. Native fixture images can resize at unrecorded dimensions; the maximum-size production response was verified separately in workerd.
- Live HTTPS, health, exact browser asset hashes, rendered app sign-in, marketing page/calculator/pilot status and private API denial passed. The public site reported zero page errors.

Actual simulator captures: [rain, dark](../../artifacts/releases/weather-service-2026-11-02-rain-dark.png), [rain, light](../../artifacts/releases/weather-service-2026-11-02-rain-light.png), [changing weather](../../artifacts/releases/weather-service-2026-11-02-changing-dark.png), [sun](../../artifacts/releases/weather-service-2026-11-02-sun-light.png), [night](../../artifacts/releases/weather-service-2026-11-02-night-dark.png). [Live sign-in render](../../artifacts/releases/weather-service-2026-11-02-live-app.png).

The simulator uses generated renderer fixtures; the runtime test uses fixture authentication. Authenticated production artwork, provider acceptance and the user's physical device were not inspected. No new iOS archive or upload was performed. Build 20 remains Testing in Margaret Internal.

[Release receipt](../../artifacts/releases/weather-service-2026-11-02.json) · [Live checks](../../artifacts/releases/cloudflare-weather-2026-11-02-live.json).
