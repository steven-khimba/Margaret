# Margaret application service — 1 November 2026

Status: **Cloudflare-only backend deployed; Apple provider configured; successful user sign-in and workspace verification pending**.

The application origin is <https://margaret-api.stevenkearney.workers.dev>. The marketing Worker at <https://margaret.khimba.ai> remains separate and has no business database binding.

## Build 18 weather areas — 2 November 2026

Worker **a1b81b2c-c0ec-4e3c-b550-aa5ebab40863** serves commit **4404c2c**, matching TestFlight **0.1.0 (18)**. New clients request approximately 10 km-wide forecast cells with latitude-adjusted longitude spacing. Older clients retain their original grid, preserving installed coordinate validation. The device's 30-minute cache, job time windows and hourly provider reservations stay unchanged. No schema, credentials or feature flags changed.

The frozen source passed 179 repository tests, 65 guard assertions, 11 browser journeys, audit and Worker dry run. Live TLS, rendered sign-in, exact asset hashes and anonymous API denial passed. The separate marketing calculator confirmed **2 × €250 = €500.00**, its pilot page rendered and the public business API remained unavailable (503). A direct MET Norway request for a public grid point returned matching coordinates and 89 periods; authenticated customer-workspace and physical-device acceptance remain unverified. [Receipt](../artifacts/releases/cloudflare-build-18-live.json).

## Build 17 weather visibility — 2 November 2026

Worker **652cfcf7-b83c-412c-866a-353a587936b8** serves commit **774a535**, matching TestFlight **0.1.0 (17)**. Shared weather PNGs have clearer sky colours, cloud silhouettes and rain strokes while retaining feathered time transitions. The native client caches forecasts and artwork for 30 minutes on the device. No schema, credentials or feature flags changed.

The frozen source passed the full repository gate, browser journeys, audit and Worker dry run before publication. Live TLS, rendered sign-in, health, exact JavaScript/CSS hashes and anonymous private-API denial passed. The separate marketing calculator confirmed **2 × €250 = €500.00**, the pilot page rendered and its business API remained unavailable (503). Authenticated live weather-provider and physical-device acceptance remain unverified. [Receipt](../artifacts/releases/cloudflare-build-17-live.json).

## Build 16 matching API — 2 November 2026

Worker **852b7350-3e51-4af8-90d4-972c4f2ed2d8** serves commit **135d1b5**, matching TestFlight **0.1.0 (16)**. It adds shared weather PNG rendering, customer contact editing, native Gmail handoff and commercial documents. Existing private SQLite workspaces receive additive column/table support. No store was reset and no credential changed. Live voice stays enabled; automatic learning and text generation stay disabled.

Live HTTPS, health, rendered sign-in, exact web asset hashes and anonymous denial of jobs, customers, learning, document and weather-artwork routes passed. The separate marketing calculator returned **€450.00**, its pilot page rendered and its business API remained unavailable (503). Authenticated live provider and physical-device acceptance remain separate. [Receipt](../artifacts/releases/cloudflare-build-16-live.json).

## Build 12 matching API — 2 November 2026

Worker **990414a1-5a2e-49e1-a6fe-8c03ec7f11e6** deploys the checked customer-isolation and upgrade fixes from commit **9a099bd**, matching the build 12 client. Private workspace migrations advance lazily through the tested forward migration path. No live customer workspace or provider mutation was performed to smoke-test the deployment. Automatic learning and text generation remain disabled; existing voice configuration is retained.

The frozen-source asset SHA-256 matches the live HTTPS JavaScript. Health returns 200; anonymous jobs, customers and learning-settings routes return 401/no-store. The separate marketing page rendered, its calculator returned the expected total, and its pilot/private-API checks passed. Authenticated live account and physical-iPhone acceptance remain separate. [Receipt](../artifacts/releases/cloudflare-build-12-live.json).

## Native Apple sign-in backend deployed — 1 November 2026

Worker version `200de03f-4020-4560-a9ec-43b5aca9bfec` now accepts Apple's native iOS bundle audience `ie.margaret.app` alongside the existing web Services ID. Better Auth continues to verify Apple's signature, issuer, time claims and nonce. Existing web Apple redirects remain valid; no database migration, credential change or business-storage change was required.

Release checks passed: `npm run check` (81 tests, 65 guard assertions), seven browser journeys, native lint, zero audit vulnerabilities and the Worker dry run. Live TLS, rendered sign-in, checked JavaScript assets, health, anonymous API denial, anonymous session and rejection of a fabricated Apple identity all passed. The separate marketing page, calculator (€450.00), pilot page and private-API denial also passed. Receipt: `artifacts/releases/cloudflare-build-7-live.json`; rendered evidence: `artifacts/releases/cloudflare-build-7-rendered.png`. Successful real-device native Apple sign-in remains unverified.

## Previous review fixes deployed — 1 November 2026

The application Worker and web assets were deployed as version `f87703fb-21a7-4241-b64b-cd337320f91e`. Gmail consent-generation validation now accepts both existing PostgreSQL UUIDs and Cloudflare SQLite hex identifiers, retaining exact generation comparisons and reconnect fencing. No data migration or connection reset was required. Quote and assistant retries retain their operation key after an uncertain response, scoped to the business and exact request content; a validated success ends the operation.

Verification passed: `npm run check` (79 tests and 65 guard assertions), seven browser journeys including lost-response recovery, zero audit vulnerabilities and a Worker dry run. The browser suite used a separate fixture port because another native test session was active. Live HTTPS checks returned 200 for the page and health, 401/no-store for anonymous workspace routes, and null for the anonymous session. The deployed JavaScript hash matches the checked build and the live sign-in screen renders. The separate marketing hostname, calculator (€450.00), pilot page and private-API denial all passed. Evidence: `artifacts/releases/cloudflare-build-6-live.json` and `artifacts/releases/cloudflare-build-6-rendered.jpg`. Gmail and assistant regressions used fixtures; no live mailbox or assistant request was made.

## Provisioned

- Worker: `margaret-api`, serving the web app and authenticated API.
- Authentication D1: `margaret-auth`, ID `a8bc5244-f804-430f-bf83-1d790470e076`, EU jurisdiction, EEUR primary location; authentication migration applied.
- Directory D1: `margaret-directory`, ID `7f3b073a-3b62-4ebe-bbcc-f28d2b125ae5`, EU jurisdiction, EEUR primary location. Initial migration `0001_directory.sql` applied remotely.
- `AUTH_SECRET`: 48 cryptographically random bytes uploaded directly to Worker secret storage. No secret value is committed.
- `WEB_ORIGIN` and `PUBLIC_URL`: the application origin. Live voice remains disabled.
- Email Sending: the signed-in Cloudflare dashboard confirms `khimba.ai` is onboarded with DNS configured. The Worker `EMAIL` binding requires no separate email API token. `AUTH_EMAIL_FROM` is set to `margaret@khimba.ai` in the deployment configuration.
- Inbound email: `margaret@khimba.ai` is active in Cloudflare Email Routing, forwarding to the existing verified owner inbox, as the domain's other addresses do. Evidence: `artifacts/releases/margaret-email-routing.jpg`. A live sign-in message sent at 16:55:38 UTC was verified in the destination Gmail INBOX through the connected Gmail tool. No authentication code is stored in this receipt. Successful live sign-in and business-object initialization are still awaiting user code entry.

## Cloudflare-only business storage

The user explicitly requested Cloudflare exclusively. The production Worker now uses a D1 membership directory and a private SQLite Durable Object per business, with EU jurisdiction selected in code. No Neon account, external PostgreSQL database or Hyperdrive configuration was created. [Storage architecture and isolation](cloudflare-storage.md) records the replacement for PostgreSQL RLS and the local-runtime verification boundary.

The previous deployed Worker version `40f4c9e3-5f9e-4aee-9832-b8bece38da07` served sign-in but returned 503 for business requests because it had no business storage. The replacement is now deployed as version `6a2428a9-0fc1-49cb-bc6e-d6c32575f438`, with AUTH_DB, DIRECTORY_DB, WORKSPACES, EMAIL and static assets bound. Native Node HTTPS checks returned `/health` 200, `/` 200, anonymous `/auth/get-session` 200/null, and anonymous `/api/jobs` 401 with `Cache-Control: no-store`. The live sign-in page renders all four methods. The separate marketing hostname still returns 503/no-store for `/api/jobs`; its live calculator returned €450.00 for three days at €150. Python urllib requests received Cloudflare edge code 1010; the Node client and browser passed without disabling TLS verification.

## Remaining release checks

1. Completed: `npm run check` passed (68 tests, strict types, architecture, 36 guard assertions, contracts, builds and artifact checks); five browser journeys passed; audit reported zero vulnerabilities; Worker dry run passed; directory migration and Durable Object deployment succeeded. The focused migration was additionally checked from an isolated Git index snapshot: the complete baseline gate, 68 tests, five browser journeys and Worker dry run passed. This snapshot was deployed separately so concurrent native/tooling edits are not part of the release.
2. HTTPS, anonymous API denial, the rendered application and real email delivery are verified. User code entry is pending. Verify workspace creation, jobs, notes, isolation and session revocation after sign-in. Local captured-email tests do not prove live business storage.
3. Apple completed at 18:39 UTC on 1 November 2026: Services ID `ie.margaret.app.auth` is associated with `ie.margaret.app`; its exact HTTPS callback is registered and both Apple credentials are installed as Worker secrets. The secret change deployed version `b6b47c8d-9453-4c73-95c9-2e52fa086b2c`, retaining the existing Worker code and assets. The live native start now returns 302 to Apple, and Apple's rendered page identifies Margaret. User authentication and the return to the iPhone remain unverified. See the [Apple configuration, evidence and expiry receipt](apple-sign-in.md). Google and Microsoft still need registration and credentials; their callback paths remain `/auth/callback/google` and `/auth/callback/microsoft`.
4. [TestFlight distribution](ios-testflight.md) is complete for `stevenkearney@gmail.com`: Margaret Internal has build 0.1.0 (2) and one invited tester; the invitation arrived in Gmail. Physical-device installation and live workspace verification remain pending. Its embedded backend URL matches this application origin.

Do not put credentials into chat, tracked configuration, screenshots or release notes. Cloudflare Email Routing forwards messages to an existing inbox; it does not create a separate mailbox application.
