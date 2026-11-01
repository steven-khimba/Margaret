# Operations and deployment

## Environment separation

Keep development, staging and production databases, authentication stores, OAuth credentials, mailboxes, Xero organisations, buckets and subscriptions separate. Never copy customer data into tests. Local development authentication must never be deployed; the Worker imports only the production entrypoint.

## Cloudflare production storage

Production hosting, account/session storage, business membership, business records and transactional email use Cloudflare. Apply D1 authentication and directory migrations separately, then deploy the SQLite Durable Object class through `apps/api/wrangler.jsonc`. The first authenticated request initializes each business database atomically. The Worker selects the EU object jurisdiction and checks live D1 membership on every request. Never expose the object binding to untrusted Workers or permit client-supplied identity headers. See [the storage decision](cloudflare-storage.md) and [deployment receipt](cloudflare-setup.md).

No external PostgreSQL database, Neon project or Hyperdrive binding is needed. Existing PostgreSQL support is for local development and historical regression coverage only.

## Local PostgreSQL adapter and historical migrations

For a separately operated local PostgreSQL test database, apply migrations using `MIGRATION_DATABASE_URL` and `npm run db:migrate`. Use separate migration-owner and runtime roles. The runtime role must be NOSUPERUSER NOBYPASSRLS and must not own application tables.

Run `npm run db:roles` after migrations using the database/schema/role administrator connection in `MIGRATION_DATABASE_URL`. This applies the versioned grants in `packages/db/roles.sql`, creates the NOLOGIN groups `margaret_runtime` and `margaret_quote_owner`, and assigns the public quote functions to the latter. Grant `margaret_runtime` to the dedicated API login; do not grant the quote-owner group to that login. The API login must have no other privileged role membership.

The runtime group has SELECT/INSERT on businesses and memberships, plus column-level `UPDATE(id)` on businesses so `SELECT id ... FOR UPDATE` can serialize AI reservations, Gmail imports and consent changes without granting business-settings updates. Domain-table privileges are listed explicitly; no automatic ALL TABLES grants are used. The group cannot read `quote_access_tokens` and may only execute the public quote functions.

The function-owner group has SELECT on token mappings, quotes **and jobs**, UPDATE on quotes/jobs, and INSERT on audit. Reading jobs is required by both job locking and guarded updates. Both functions establish their own business context from an unguessable token; forced RLS remains enabled. Neither group is a superuser or can bypass RLS. Run the provisioning command as an administrator capable of managing the two group roles and function ownership; migrations on an existing database must run as the function owner or a role authorised to replace its functions.

Migration `0006_quote_publication.sql` adds the owner-published quote pointer and upgrades public lookup/acceptance in place. Apply it before running the updated API, then rerun the role-grant command. Local development now records applied migrations so a restart cannot replace the fixed functions with an older migration.

Migration `0007_connection_generation.sql` adds a consent generation to existing and new mailbox connections. Apply it before running this API version. Reconnecting replaces that generation even for the same mailbox; token refresh preserves it. Gmail imports and message listings check the captured generation under the business lock before saving or returning results. Disconnect invalidates outstanding results without waiting for metadata requests; an already-running provider request may finish, but its stale data is rejected.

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
