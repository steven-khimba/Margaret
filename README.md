# Margaret

A voice-first assistant for independent contractors and small crews in Ireland and the UK.

This repository contains the first working local implementation of the agreed architecture. It is **not a production-ready implementation of the full launch plan**. The implemented journey is enquiry → site notes → quote → owner approval → customer acceptance. Live provider verification, voice execution, invoicing, calendar synchronisation, paid subscriptions remain incomplete. Customer-isolated learning is implemented behind server flags and owner opt-in; live model evaluation and voice acceptance remain pending. See [self-learning](docs/self-learning.md). See [implementation status](docs/implementation-status.md).

## Run locally

Requires Node 24.16 or newer and npm. Docker and a separate Postgres installation are not required. Sign-in is mandatory; the isolated browser test server captures email codes without provider credentials. See [authentication setup](docs/authentication.md).

```sh
npm ci
npm run dev
```

- Web workspace: http://127.0.0.1:5188
- Marketing site: http://127.0.0.1:4321
- API: http://127.0.0.1:8787/health

The local API binds to loopback and requires authentication. It saves business records in `.data` with PGlite and local authentication records in SQLite. The Cloudflare entrypoint uses D1 for authentication, Cloudflare Email Service for sign-in codes, a separate D1 membership directory, and private SQLite Durable Objects for business data. See [Cloudflare deployment status](docs/cloudflare-setup.md) for live verification and remaining provider credentials.

Create an enquiry, add a note, prepare a quote, then approve it in Approvals. Open the customer link to accept the quote. This sends no email. Data starts empty: no invented customers or sales figures are included.

Optional text AI: export `OPENAI_API_KEY` before starting the API. “Ask Margaret” retrieves scoped business/customer/job memories and produces a response without business-action tools. Owner-enabled learning can extract preferences in the background; it never sends messages or approves actions. History remains until deleted. Customer identities are never merged by name or email. Requests use `store:false` and a configurable 100-task monthly local allowance. An attempted provider request counts toward the allowance, including failures.

## Verification

```sh
npm run verify
```

Browser tests use installed Google Chrome, isolated in-memory databases and a test-only email inbox. They never contact customers or accounting services. `npm run contracts` regenerates the implemented OpenAPI request contracts; response DTO generation for native clients remains future work.

## Gmail pilot

A read-only OAuth connector and manual enquiry import are implemented. Google app credentials and human consent are still required. Follow [Google setup](docs/google-setup.md). Xero is deferred for the current pilot.

## Native apps

Unreleased iOS source includes a native **Call Margaret** flow and a bounded server coordinator. A restricted server key was created and real synthetic-audio job creation passed in isolated WebSocket and WebRTC tests. The API has voice enabled and TestFlight build 0.1.0 (11) is distributed to Margaret Internal. Physical-device verification remains outstanding. See [native calling](docs/native-voice.md).

- iOS: open `apps/ios/Margaret.xcodeproj`, or regenerate it with `xcodegen generate` in `apps/ios`. The current source requires sign-in, stores sessions in Keychain, and uses the authenticated service for jobs and notes. Configure `MARGARET_SERVICE_URL` for a real HTTPS backend. Debug UI tests use the loopback-only `MARGARET_AUTH_URL` override. See [TestFlight release status](docs/ios-testflight.md).
- Android: open `apps/android` in Android Studio with JDK 17, Android SDK 36 and Gradle 8.13. The emulator uses `10.0.2.2:8787`. The Compose foundation supports the same basic jobs/notes flow. Android compilation has not been verified on this machine.

Android currently uses development-only networking. Existing iOS archives contain the earlier standalone pilot. Current source adds authentication, but live identity-provider acceptance, email delivery, voice, business integrations and native commercial approvals remain unverified or unfinished. The public Cloudflare site does not host its business data.

## Project layout

`apps/api` is the Hono API with Node/PGlite and Cloudflare Worker/SQLite Durable Object entrypoints. `apps/web` is React. `apps/site` is Astro. `apps/ios` and `apps/android` contain native clients. `packages/domain` contains validation, integer money calculations and job transitions. `packages/db` contains current SQL schemas and the database interface.

Read [operations](docs/operations.md), [API contracts](docs/openapi.json), and [remaining implementation work](docs/implementation-status.md) before provisioning or deploying.

## Strict engineering rules

`npm run check` enforces lint, formatting, dependency boundaries, architecture regression checks, strict types, contracts, tests and builds. Read [architecture rules](docs/architecture-rules.md) and [AGENTS.md](AGENTS.md). Existing prototype type debt is pinned; no new explicit `any` annotations are allowed.

All verification runs locally. Use `npm run verify` for repository checks, browser journeys, the dependency audit and a Worker dry run. Run native lint, simulator tests, archives and signing locally as required for native changes. GitHub hosts Git and pull requests; GitHub Actions is disabled for this repository, and remote CI is not a merge gate.

## Public deployment

The marketing site is deployed at https://margaret.khimba.ai, with a fallback at https://margaret-site.stevenkearney.workers.dev. The hosted business workspace remains unavailable until production identity and database setup are complete. See the [deployment receipt](docs/deployment.md).
