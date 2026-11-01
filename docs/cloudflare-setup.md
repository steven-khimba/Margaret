# Margaret application service — 1 November 2026

Status: **infrastructure deployed; not ready for users or TestFlight**.

The application origin is <https://margaret-api.stevenkearney.workers.dev>. The marketing Worker at <https://margaret.khimba.ai> remains separate and has no business database binding.

## Provisioned

- Worker: `margaret-api`, serving the built web app and the existing authenticated API entrypoint.
- D1: `margaret-auth`, ID `a8bc5244-f804-430f-bf83-1d790470e076`, created with EU jurisdiction; Cloudflare reported EEUR as its primary location.
- Authentication migration `0001_auth.sql` applied remotely; the follow-up migration listing reports none pending.
- `AUTH_SECRET` generated from 48 cryptographically random bytes and uploaded directly to Worker secret storage. No secret value is committed.
- `WEB_ORIGIN` and `PUBLIC_URL` both reference the application origin. Live voice remains disabled.
- Initial deployment: `b6032a79-03e5-46e5-8e18-3b2f96b7602a`; deployment after adding the signing secret: `40f4c9e3-5f9e-4aee-9832-b8bece38da07`.

## Live checks

After the secret deployment, HTTPS certificate verification passed and `/` returned 200. `/auth/get-session` returned 200 with `null` for an anonymous request and `Cache-Control: no-store`, exercising the live authentication route. `/api/jobs` returned 503 with “The workspace is not configured”, as expected without Hyperdrive. The marketing hostname's `/api/jobs` still returned 503 and did not expose a development account.

These are HTTP and deployment checks, not successful user sign-in. Live rendered-page review was unavailable because browser access is disabled in Work settings. No marketing code was redeployed; its calculator was not changed or newly exercised in this deployment.

## Remaining configuration

1. Refresh Cloudflare authorization with email sending access. The current token lacks `email_sending:write`; email service inspection returned authentication error 10000. Onboard the sender domain, verify DNS, and set `AUTH_EMAIL_FROM`. The `EMAIL` binding alone does not establish delivery. No live email has been sent.
2. Provision a dedicated EU PostgreSQL database and restricted runtime login, run the business migrations and role setup, and attach Cloudflare Hyperdrive as `HYPERDRIVE`. No Hyperdrive configurations or dedicated PostgreSQL credentials were available. Preserve the existing PostgreSQL tenant predicates and row-level security; the D1 database is only for authentication.
3. Register Margaret's Apple, Google and Microsoft login applications and install their secrets. Callback URLs are the application origin plus `/auth/callback/apple`, `/auth/callback/google`, and `/auth/callback/microsoft`. No provider credentials are configured yet.
4. Verify real email and social sign-in, workspace creation, jobs, notes, cross-business denial and session revocation at the application origin. Only then set the iOS release origin and proceed with [TestFlight](ios-testflight.md).

Account setup requires browser access or the dedicated credentials described in [authentication setup](authentication.md). Do not put credentials into chat, tracked configuration, screenshots or release notes.
