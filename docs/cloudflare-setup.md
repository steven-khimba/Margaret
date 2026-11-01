# Margaret application service — 1 November 2026

Status: **Cloudflare-only backend deployed; live sign-in and provider verification pending**.

The application origin is <https://margaret-api.stevenkearney.workers.dev>. The marketing Worker at <https://margaret.khimba.ai> remains separate and has no business database binding.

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
3. Register Margaret's Apple, Google and Microsoft login applications and install their secrets. Callback URLs are the application origin plus `/auth/callback/apple`, `/auth/callback/google`, and `/auth/callback/microsoft`. No provider credentials are configured yet.
4. [TestFlight distribution](ios-testflight.md) is complete for `stevenkearney@gmail.com`: Margaret Internal has build 0.1.0 (2) and one invited tester; the invitation arrived in Gmail. Physical-device installation and live workspace verification remain pending. Its embedded backend URL matches this application origin.

Do not put credentials into chat, tracked configuration, screenshots or release notes. Cloudflare Email Routing forwards messages to an existing inbox; it does not create a separate mailbox application.
