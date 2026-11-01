# Cloudflare-only production storage

Decision: 1 November 2026, following the owner's instruction to use Cloudflare exclusively. No Neon, external PostgreSQL host or Hyperdrive connection is required by the production Worker.

## Storage and isolation

`AUTH_DB` is a Cloudflare D1 database for Better Auth accounts, hashed email codes, sessions and native handoff grants. `DIRECTORY_DB` is a separate D1 database for businesses and membership. A unique owner key and atomic D1 batch prevent concurrent creation of duplicate owner businesses.

The Worker verifies the session and reads membership from the directory on every business request. It removes client-supplied internal identity headers, selects the business's private `BusinessWorkspace` Durable Object, and forwards the verified principal through the private binding. Durable Object names use business UUIDs within the EU jurisdiction. A UUID is a routing key, not an access credential.

Each business has its own SQLite database. Physical separation and fixed-business CHECK constraints replace PostgreSQL RLS in production; business predicates and the transaction scope check remain. The old PostgreSQL migrations and RLS regression tests remain for the local development adapter. They are not a production hosting dependency. This is an explicit storage architecture change, not a claim that SQLite supports PostgreSQL RLS.

Commercial writes use SQLite storage transactions inside an object concurrency lock. Rejected operations roll back before typed HTTP errors leave the lock. An audit failure must roll back its business mutation. Exact-content approval hashes, optimistic versions and idempotency keys are unchanged. Owner checks used by deferred Gmail operations consult current directory membership.

Public quote tokens and Gmail OAuth state include a business UUID prefix for routing. The remaining random credential and full-token hash validation remain mandatory. Public requests cannot initialize a workspace or obtain general business access. Published quote pointers, expiry, cancellation and idempotent acceptance are checked inside the selected business database.

## Schema lifecycle

`packages/db/directory-migrations` contains forward D1 migrations. `packages/db/src/cloudflare-schema.ts` initializes private workspace schema version 1 atomically on the first authenticated request. Existing identity rows are checked against the selected business. The learning migrations then advance the workspace to version 3, including a forward step for both previously shipped version-2 schemas. Future workspace schema changes must introduce an explicit versioned migration before serving requests; do not silently edit the v1 schema and assume existing objects were upgraded.

No production business data existed in the previously unconfigured PostgreSQL connection. There is no customer-data transfer from Neon. Local pilot data is not silently uploaded.

## Verification boundaries

`tests/cloudflare-workspace.test.ts` runs the real bundled Worker, D1 and SQLite Durable Objects in local workerd. It covers authentication, private business separation, spoofed-header denial, transaction rollback, fixed-tenant constraints, persistence after eviction, crew access and revocation, concurrent business creation, quote approval retries and acceptance. The isolated fixture captures email and substitutes only workerd's unsupported jurisdiction selector. These tests do not prove live email delivery, provider completion or EU placement.

Cloudflare's production code uses the EU jurisdiction selector. Live deployment and acceptance evidence belong in [the deployment receipt](cloudflare-setup.md). Apple, Google and Microsoft remain the requested external identity providers; Margaret's application hosting, auth/session store, business storage and transactional email remain on Cloudflare. Live voice, billing and other deferred integrations remain disabled.

## References

- [Durable Object data location](https://developers.cloudflare.com/durable-objects/reference/data-location/)
- [SQLite storage transactions](https://developers.cloudflare.com/durable-objects/api/sqlite-storage-api/)
