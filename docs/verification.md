# Verification receipt

## Current authentication review fixes

The final local check on 1 November 2026 passed all 63 unit/integration tests and all five Chrome journeys. Four focused native session/Keychain tests and the signed Pro Max simulator UI journey also passed. The dependency audit reported zero vulnerabilities and the application Worker dry run succeeded. See [authentication verification](authentication.md#verified-result-1-november-2026) for coverage, reports and the separate live-provider/device limitations. The receipts below describe earlier stages of development.

## Initial implementation

Executed locally on 1 November 2026:

- TypeScript strict typecheck: passed.
- Generated OpenAPI drift check: passed.
- API/domain integration tests: 19 passed, using embedded PostgreSQL.
- Chrome end-to-end tests: 2 passed (quote journey and phone memory/navigation).
- React and Astro production builds: passed.
- iOS simulator build: passed, Xcode 27.1, unsigned. No physical-device or TestFlight claim.
- Cloudflare Worker dry-run bundle: passed. No cloud deployment claim.
- npm dependency audit: no known vulnerabilities at the time checked.
- Web app production layout inspection: no findings at 1440, 768 and 390 pixels; screenshots reviewed.
- Marketing screenshots reviewed at desktop and phone sizes. The custom design gate reported motion/spacing issues during development; subsequent CSS addressed these. Lack of product footage is intentional. This does not establish store acceptance, Google verification or production performance.

Gmail OAuth tests mock Google's token and profile responses. They establish state/cookie binding, PKCE setup, encrypted token storage, replay rejection and idempotent enquiry import. The confirmed pilot mailbox has not been connected; Google OAuth app credentials and user consent are outstanding.

Android has not been compiled: no working JDK/Android SDK toolchain was available. Xero was explicitly deferred by the user. Live voice, background sync, billing, offline persistence, automated learning, and production reliability targets are not verified or complete.

## Strict-gate and public-site update

The strict gate now includes formatting, typed promise linting, module boundaries, negative guard fixtures, a frozen register of existing explicit-any debt, stricter compiler flags and production artifact scanning. After the route/component refactor, 23 unit/integration tests and two local Chrome browser tests pass. See [engineering rules](architecture-rules.md) and the [deployment receipt](deployment.md) for the live public-site evidence and DNS cache qualification.
