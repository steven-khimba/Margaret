# Operations and deployment

## Environment separation

Keep development, staging and production databases, authentication stores, OAuth credentials, mailboxes, Xero organisations, buckets and subscriptions separate. Never copy customer data into tests. Local development authentication must never be deployed; the Worker imports only the production entrypoint.

## Cloudflare production storage

Production hosting, account/session storage, business membership, business records and transactional email use Cloudflare. Initialize empty D1 authentication and directory databases from `packages/db/schema/auth.sql` and `packages/db/schema/directory.sql`, then deploy the SQLite Durable Object class through `apps/api/wrangler.jsonc`. The first authenticated request initializes each business database atomically. The Worker selects the EU object jurisdiction and checks live D1 membership on every request. Never expose the object binding to untrusted Workers or permit client-supplied identity headers. See [the storage decision](cloudflare-storage.md) and [deployment receipt](cloudflare-setup.md).

No external PostgreSQL database, Neon project or Hyperdrive binding is needed. Existing PostgreSQL support is for local development and regression coverage only.

D1 initialization from the repository root uses `npm exec -w @margaret/api -- wrangler d1 execute margaret-auth --remote --file ../../packages/db/schema/auth.sql` and the equivalent command for `margaret-directory` with `directory.sql`. Run these against newly provisioned empty databases. The Wrangler `migrations` entry registers the SQLite Durable Object class; it is platform configuration, not application schema history.

Margaret is greenfield: schemas describe only the current structure. There is no migration ledger, backfill or upgrade compatibility path. After a schema change, recreate disposable development/pilot stores before using the new code. Initialization does not reset existing stores, and deployment alone does not rebuild them. Local PGlite initializes once in the `postgres` subdirectory of `MARGARET_DATA_DIR` (default `.data`), alongside separate authentication and token files; subsequent starts retain its contents. `npm run db:init` is a transactional, one-time initialization and rejects an already initialized database.

## Fresh database initialization

For an empty local PostgreSQL test database, initialize `packages/db/schema/postgres.sql` using `DATABASE_ADMIN_URL` and `npm run db:init`. Use separate schema-owner and runtime roles. The runtime role must be NOSUPERUSER NOBYPASSRLS and must not own application tables.

Run `npm run db:roles` after schema initialization using the database/schema/role administrator connection in `DATABASE_ADMIN_URL`. This applies the grants in `packages/db/roles.sql`, creates the NOLOGIN groups `margaret_runtime` and `margaret_quote_owner`, and assigns the public quote functions to the latter. Grant `margaret_runtime` to the dedicated API login; do not grant the quote-owner group to that login. The API login must have no other privileged role membership.

The runtime group has SELECT/INSERT on businesses and memberships, plus column-level `UPDATE(id)` on businesses so `SELECT id ... FOR UPDATE` can serialize AI reservations, Gmail imports and consent changes without granting business-settings updates. Domain-table privileges are listed explicitly; no automatic ALL TABLES grants are used. The group cannot read `quote_access_tokens` and may only execute the public quote functions.

The function-owner group has SELECT on token mappings, quotes **and jobs**, UPDATE on quotes/jobs, and INSERT on audit. Reading jobs is required by both job locking and guarded updates. Both functions establish their own business context from an unguessable token; forced RLS remains enabled. Neither group is a superuser or can bypass RLS. Run the provisioning command as an administrator capable of managing the two group roles and function ownership.

The current schema includes the owner-published quote pointer and consent generations. Publication requires an explicit owner-approved pointer, independent of draft numbering. Reconnecting replaces that generation even for the same mailbox; token refresh preserves it. Gmail imports and message listings check the captured generation under the business lock before saving or returning results. Disconnect invalidates outstanding results without waiting for metadata requests; an already-running provider request may finish, but its stale data is rejected.

API transactions set `app.business_id` from a verified membership using transaction-local configuration. Test the local runtime role against two tenants. PGlite RLS tests do not prove the production SQLite isolation boundary; the workerd suite covers that separately.

## Cloudflare

Use the application origin for WEB_ORIGIN and PUBLIC_URL. Keep AUTH_SECRET and identity-provider credentials in Worker secret storage. Bind AUTH_DB, DIRECTORY_DB, WORKSPACES and EMAIL. Do not put credentials in tracked files. The independent marketing Worker must have no business bindings.

The API explicitly disables invocation logs and traces because quote URLs contain bearer credentials and OAuth callback URLs contain sensitive parameters. Retain only sanitized application diagnostics; the error handler records the error class, without request URLs or customer content. Do not enable URL capture in platform logging, tracing or downstream exports.

There are no Queues, Workflows or R2 integrations; the business-storage Durable Object does not implement background provider work. Do not advertise provider synchronisation, offline files or voice task continuity until those implementations and integration tests exist.

## Authentication

Better Auth runs on the Worker with D1 storage. Browsers use HttpOnly cookies and iOS uses Keychain bearer sessions with a PKCE-bound native handoff. Configure Apple, Google and Microsoft applications with exact callback URLs; email uses a one-time code through Cloudflare Email Sending. Account linking by matching email is disabled. See [authentication setup](authentication.md).

## AI

The optional local text assistant requires an API key; the Cloudflare production composition does not enable it. It retrieves confirmed business memories and recent jobs but has no execution tools. LIVE is disabled by default. The experimental session endpoint must remain disabled: it lacks server-side session coordination, usage reconciliation, tool authorisation, and browser/native transport clients. Never enable it for a paid or customer deployment.

AI task reservations are serialised on the business row and deduplicated by operation ID. An interrupted request can remain `running`; reconciliation for stale reservations is not implemented. Failed attempts count toward the cap. There are no automatic retry loops.

## Release gates

Before production: complete provider integrations and verification; deploy private EU file storage; add background workers and reconciliation; implement app-wide member management, notifications, offline storage, billing, account deletion, retention jobs, rate limiting, customer support controls and incident procedures. Complete the independent security review and full plan acceptance suite.

Configure database point-in-time recovery and conduct a restore exercise. RPO/RTO targets in the architecture plan are targets, not capabilities demonstrated by this repository.
