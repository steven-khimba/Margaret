# Cloudflare-only production storage

Decision: 1 November 2026, following the owner's instruction to use Cloudflare exclusively. No Neon, external PostgreSQL host or Hyperdrive connection is required by the production Worker.

## Storage and isolation

`AUTH_DB` is a Cloudflare D1 database for Better Auth accounts, hashed email codes, sessions and native handoff grants. `DIRECTORY_DB` is a separate D1 database for businesses and membership. A unique owner key and atomic D1 batch prevent concurrent creation of duplicate owner businesses.

The Worker verifies the session and reads membership from the directory on every business request. It removes client-supplied internal identity headers, selects the business's private `BusinessWorkspace` Durable Object, and forwards the verified principal through the private binding. Durable Object names use business UUIDs within the EU jurisdiction. A UUID is a routing key, not an access credential.

Each business has its own SQLite database. Physical separation and fixed-business CHECK constraints replace PostgreSQL RLS in production; business predicates and the transaction scope check remain. The current PostgreSQL schema and RLS regression tests remain for the local development adapter. They are not a production hosting dependency. This is an explicit storage architecture change, not a claim that SQLite supports PostgreSQL RLS.

Commercial writes use SQLite storage transactions inside an object concurrency lock. Rejected operations roll back before typed HTTP errors leave the lock. An audit failure must roll back its business mutation. Exact-content approval hashes, optimistic versions and idempotency keys are unchanged. Owner checks used by deferred Gmail operations consult current directory membership.

Manual enquiry and note creation require an `Idempotency-Key`. Their namespaced receipts share the existing `assistant_tasks` store, binding the verified actor and canonical input to the committed response. Receipt, record, learning source and audit commit or roll back together. Retries recheck note access and customer context. The web workspace retains uncertain keys while mounted; iOS persists each pending request and its key with the draft in the protected signed-in workspace, including its learning preference. Completion clears the pending request and unchanged draft atomically, including across app restarts. New quote submissions also require `customerId` and `contextVersion`; persisted older approval records remain readable. Release the API and updated clients together: older clients without the required keys or quote context fail validation rather than perform an unsafe save.

Public quote tokens and Gmail OAuth state include a business UUID prefix for routing. The remaining random credential and full-token hash validation remain mandatory. Public requests cannot initialize a workspace or obtain general business access. Published quote pointers, expiry, cancellation and idempotent acceptance are checked inside the selected business database.

## Schema lifecycle

`packages/db/schema/auth.sql` and `directory.sql` initialize empty D1 stores. `packages/db/src/cloudflare-schema.ts` creates the complete current private workspace schema atomically on the first authenticated request, including learning, note identity, scheduling and commercial documents. Existing identity rows are checked against the selected business. There is no schema-version table, historical backfill or upgrade chain. Greenfield schema changes require recreation of disposable stores; deployment alone does not reset them. The Wrangler Durable Object class-registration `migrations` setting remains required platform configuration. See [initialization commands](operations.md).

Call-note changes add `version` and `status` to existing private `notes` tables inside the workspace initialization lock. The additive upgrade preserves bodies, authors, dates and customer bindings; existing notes start active at version 1. Archive retains the row and body. Active notebook and assistant-context queries exclude archived rows. Confirmed call mutations share the atomic receipt store, bind to exact job/customer/context and note version, and recheck access on retry. Updating or archiving withdraws the old learning source and moves its automatically learned memories into review; independently confirmed owner instructions remain unchanged. Local PostgreSQL fixtures use the current schema; an existing development database needs the equivalent additive columns before using the feature.

No production business data existed in the previously unconfigured PostgreSQL connection. There is no customer-data transfer from Neon. Local pilot data is not silently uploaded.

## Verification boundaries

Jobs have a nullable `archived_at` field, added without resetting existing private workspaces. Local PostgreSQL startup applies the equivalent additive column. Archiving changes that field and the optimistic job version; it preserves the work stage, customer binding, notes, documents, published quote access and approvals. The default workspace/list contains active jobs; `GET /api/jobs?archived=true` returns archived jobs with the same membership and crew-assignment restrictions. Owners and admins can archive or restore through `POST /api/jobs/:id/archive`. Each request binds an operation UUID to its actor, job, customer context, version and target state in the existing atomic receipt store. Replaying an old archive after a restore cannot archive the job again.

`tests/cloudflare-workspace.test.ts` runs the real bundled Worker, D1 and SQLite Durable Objects in local workerd. It covers authentication, private business separation, spoofed-header denial, transaction rollback, fixed-tenant constraints, persistence after eviction, crew access and revocation, concurrent business creation, quote approval retries and acceptance. The isolated fixture captures email and substitutes only workerd's unsupported jurisdiction selector. These tests do not prove live email delivery, provider completion or EU placement.

Cloudflare's production code uses the EU jurisdiction selector. Live deployment and acceptance evidence belong in [the deployment receipt](cloudflare-setup.md). Apple, Google and Microsoft remain the requested external identity providers; Margaret's application hosting, auth/session store, business storage and transactional email remain on Cloudflare. Live voice, billing and other deferred integrations remain disabled.

## References

- [Durable Object data location](https://developers.cloudflare.com/durable-objects/reference/data-location/)
- [SQLite storage transactions](https://developers.cloudflare.com/durable-objects/api/sqlite-storage-api/)

## Weather area cache

Forecasts and provider-attempt reservations use a bounded `weather:` key space inside each existing private business object. Build 18 and later request `areaGrid: "10km-v1"`: nearby jobs share approximately 10 km-wide cells in both directions. Latitude bands are 0.09 degrees; each band has enough longitude columns to maintain approximately 10 km width, with one representative point per cell. Coordinates are canonical at the date line and rounded to four decimal places. Older clients omit the grid version and retain their original 0.05-degree cells so installed coordinate validation continues to work. Successful forecasts are cached for at least one hour, or the provider's longer expiry, with an 18-hour source-age ceiling. An atomic reservation permits at most one provider attempt per area per hour, including after failures or object eviction. Capacity pressure rejects a new area rather than evicting a recent reservation. These records contain only rounded public coordinates, forecast data and timestamps; no job, customer, address or memory content is included. No separate database or public API is introduced.

## Job note files

Note creation stores up to five attachments, totalling 5 MiB, atomically with the note and mutation receipt. The private workspace upgrade adds `note_files` metadata and `note_file_chunks` (512 KiB decoded chunks) without changing existing notes. Both tables have fixed-business checks and composite ownership foreign keys. Reads return metadata in selection order; an authorized download verifies all chunks against the recorded byte count and SHA-256 before returning a private, non-cacheable attachment. Local PostgreSQL initialization applies the additive `packages/db/schema/note-files.sql` and runtime roles grant only SELECT/INSERT on these tables. Files inherit the note's original job/customer/context access checks and remain available when a job is archived.
