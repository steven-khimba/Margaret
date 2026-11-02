# Required sign-in

The web and iOS sources require an authenticated session before opening a workspace. The sign-in UI offers Apple, Google, Microsoft and a six-digit email code. Apple was configured on 1 November 2026; Google and Microsoft still require provider credentials. Codes expire after five minutes; successful use consumes the code. The configured attempt limit is five, with an additional three authentication requests per minute per client on OTP endpoints.

Cloudflare Workers runs Better Auth 1.7.15. Cloudflare D1 stores accounts, hashed email codes, sessions, rate limits and temporary native handoff grants. Cloudflare Email Service sends codes. This replaces Auth0 and the implicit development-owner access path. Business membership uses a separate D1 directory, and each business has a private SQLite Durable Object. Production requires no external PostgreSQL host or Hyperdrive; see [the storage decision](cloudflare-storage.md).

## Sessions and isolation

The browser uses an HttpOnly session cookie. iOS stores its bearer session in Keychain, scoped to the service URL, with `WhenUnlockedThisDeviceOnly` protection. Apple uses `ASAuthorizationAppleIDProvider` and the native iOS authorization sheet. Each request binds a random state and hashed nonce; the app checks returned state and submits the identity token and original nonce directly to `/auth/sign-in/social`. Better Auth verifies Apple's signature, issuer, expiry, configured audience and nonce before issuing a Margaret session. Both the existing Apple Services ID and native bundle ID `ie.margaret.app` are accepted audiences. Google and Microsoft retain the system authentication browser: their return URL contains only a one-time code and state, and an atomic, 60-second handoff exchange requires the original PKCE verifier before returning a session token. Logout revokes the server session. Expired sessions return users to sign-in and unmount the workspace.

Account linking by matching provider email is disabled. Microsoft email is not an authorization identity. Workspace access continues to resolve server-side from membership records, with business predicates, private per-business databases and fixed-tenant constraints (the local PostgreSQL adapter retains RLS). Existing customer quote links retain their deliberately limited bearer-link acceptance flow; they do not grant workspace access.

The iOS working screens now call the authenticated backend. Existing on-device pilot files are retained, but are neither shown before sign-in nor silently uploaded into a new account. Prior signed archives still contain their old behavior and have not been replaced or uploaded by this change.

## Production configuration

The marketing Worker remains independent. The separate `margaret-api` Worker serves the web build at `https://margaret-api.stevenkearney.workers.dev`, configured as both `WEB_ORIGIN` and `PUBLIC_URL`. Authentication and business storage are provisioned. Apple reaches its real sign-in page; successful user sign-in and live workspace verification remain pending. The project default `MARGARET_SERVICE_URL` is blank; uploaded builds 2 and 3 explicitly embed the application origin. See the [deployment receipt and remaining setup](cloudflare-setup.md).

1. Completed: `margaret-auth` D1 created in the EU jurisdiction, bound in `apps/api/wrangler.jsonc`, with the authentication schema applied (current source: `packages/db/schema/auth.sql`). `node --import tsx scripts/auth-schema.ts` regenerates the initial schema from the pinned configuration; greenfield schema changes update this file and require freshly initialized disposable stores.
2. Completed: `AUTH_SECRET` generated from 48 random bytes and stored as a Worker secret. Do not put it in Wrangler vars or client configuration.
3. The Cloudflare dashboard confirms `khimba.ai` is onboarded for Email Sending. `AUTH_EMAIL_FROM` is `margaret@khimba.ai`; its inbound alias is active and forwards to the existing verified owner inbox. The Worker binding sends without a separate API token. A live code email was verified in the owner inbox on 1 November 2026; successful live sign-in still needs user code entry.
4. Completed for Apple: Services ID `ie.margaret.app.auth`, associated with primary App ID `ie.margaret.app`, and `APPLE_CLIENT_ID` / `APPLE_CLIENT_SECRET` installed as Worker secrets. The client-secret JWT expires on **30 April 2027 at 18:39:13 UTC** and must be replaced before then; see the [Apple setup and rotation receipt](apple-sign-in.md). Register Google web credentials (`LOGIN_GOOGLE_CLIENT_ID`, `LOGIN_GOOGLE_CLIENT_SECRET`) and Microsoft credentials (`MICROSOFT_CLIENT_ID`, `MICROSOFT_CLIENT_SECRET`) separately. Google login credentials are separate from the read-only Gmail connector credentials. Microsoft should allow the intended organizational and personal accounts and supply its email claim. Temporary state cookies use Secure, HttpOnly and SameSite=None for Apple's cross-site POST; the ordinary session cookie retains its default SameSite policy.
5. Register these exact HTTPS callback paths on the chosen workspace origin: `/auth/callback/apple`, `/auth/callback/google`, and `/auth/callback/microsoft`.
6. Completed: directory D1 schema and `BusinessWorkspace` SQLite Durable Object class registration deployed. Verify business creation, isolation, persistence and revocation through the live application. Authentication storage alone does not configure business storage.

Email delivery is awaited, and delivery failures return an error rather than claiming a code was sent. No provider credentials were invented, reused from unrelated applications, or published. Missing configuration fails closed. Cloudflare infrastructure has been deployed. TestFlight distribution is recorded separately in [release status](ios-testflight.md). The earlier Apple web-provider configuration fix required no replacement binary. The native Apple audience update is now deployed; signed iOS build 0.1.0 (7), including the Sign in with Apple entitlement, was accepted by Apple. Build 7 is now Testing in the existing Margaret Internal group, with saved testing notes. Physical-device Apple sign-in remains unverified.

## Local verification

`npm run check` covers typed authentication boundaries, the existing business workflows, OTP hashing/reuse/expiry/attempts, session revocation, native PKCE consumption, social redirect state, Apple cookie attributes, anonymous denial and cross-business denial. `npm run test:e2e` uses `tests/e2e/server.ts`, an isolated in-memory backend that captures email codes instead of sending them, and signs in through the real browser form before each journey. This test-only inbox endpoint is outside the application graph. Test clients use distinct simulated Cloudflare IP addresses so production rate limits remain enabled.

For native UI tests, run `node --import tsx tests/e2e/server.ts` on loopback port 8799, then run the MargaretUITests scheme on the iPhone 18 Pro Max simulator. Keep simulator code signing enabled: unsigned builds cannot access Keychain. Only Debug builds accept the `MARGARET_AUTH_URL` loopback override. The UI test enters a captured email code, creates or selects its workspace, saves an enquiry and note, verifies persistence after relaunch, and signs out. Test email delivery and provider redirect checks are not live provider acceptance.

Ordinary `npm run dev` also requires authentication. Its local SQLite authentication store supports configured social providers; it deliberately refuses outbound email without the Cloudflare Email binding. It no longer provides automatic owner access.

## Session and retry behavior

The unused HTTP OTP checking endpoint is disabled in the shared authentication configuration. Clients submit codes through email sign-in, which atomically consumes a successful code and enforces the attempt limit. Browser session reads and authenticated business requests forward renewed session cookies to the browser and use `Cache-Control: no-store`.

Native sign-out immediately removes the local user and Keychain token, then attempts server revocation with the previous token. If the network is unavailable, the device remains signed out and reports that server revocation could not be confirmed; the remote session can remain valid until expiry or revocation. Responses from an earlier session cannot clear a newly signed-in account. Failed social sign-in retries retain the native state and PKCE challenge so successful recovery can return to the app.

Gmail connection callbacks under `/oauth/` reach the API in both the Worker and local web proxy. Google account sign-in continues to use the separate `/auth/callback/google` route.

## Verified result (1 November 2026)

- `npm run check`: 63 tests, lint, types, module boundaries, guard regression fixtures, contracts, production builds and public artifact checks passed.
- `npm run test:e2e`: all five browser journeys passed, including a mocked social-provider failure/retry preserving the native handoff. The workspace journeys use real session authentication and a captured test mailbox. `npm audit --audit-level=moderate` reported zero vulnerabilities.
- Native authentication unit tests: four tests passed on the iPhone 18 Pro Max simulator with signed Keychain access, covering current and stale HTTP 401s, offline sign-out, and delayed revocation after switching accounts. Report: `/tmp/margaret-fixes-unit.xcresult`. CI also runs these focused native tests.
- iPhone 18 Pro Max / iOS 27.0: the required-sign-in, enquiry, note, relaunch and sign-out UI journey passed again after the session fixes with normal simulator signing. Report: `/tmp/margaret-fixes-ui.xcresult`. This is simulator evidence, not a physical-device or TestFlight release. The older file-protection unit-test limitation was not retested.
- Cloudflare local workerd and D1: initial migration applied; real Worker session lookup, email-code sign-in, consumed-code rejection, PKCE handoff, replay rejection and logout revocation passed. The isolated `tests/e2e/cloudflare.ts` entrypoint captures test mail; it is outside the production graph. Missing email delivery reports failure. Oversized authentication bodies return 413. Missing business storage returns 503. No live email, social-provider completion, or hosted business storage was exercised.
- Worker compatibility is pinned to 2026-10-30, supported by the installed local runtime. The original production dry run used placeholder bindings; the subsequent live deployment and remaining missing bindings are recorded separately in the Cloudflare receipt.
- Web sign-in reviewed at 1440, 768 and 390px; native sign-in and workflow captures reviewed under `.taste-skill/auth/`. The inspector's single desktop whitespace warning is intentional: a focused sign-in form has no surrounding marketing content.

## References

- [Better Auth email OTP](https://better-auth.com/docs/plugins/email-otp)
- [Apple configuration](https://better-auth.com/docs/authentication/apple)
- [Google configuration](https://better-auth.com/docs/authentication/google)
- [Microsoft configuration](https://better-auth.com/docs/authentication/microsoft)
- [Cloudflare Email Workers API](https://developers.cloudflare.com/email-service/api/send-emails/workers-api/)
