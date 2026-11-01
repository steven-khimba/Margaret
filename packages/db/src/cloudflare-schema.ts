// Each business lives in a separate SQLite-backed Durable Object. The CHECK
// constraints also reject accidentally inserting another business's identifier.
export function cloudflareSchema(businessId: string): string {
  const owner = "'" + businessId.replaceAll("'", "''") + "'";
  const tenant = `text NOT NULL REFERENCES businesses(id) CHECK(business_id=${owner})`;
  const created =
    "text NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))";
  return `
CREATE TABLE IF NOT EXISTS schema_version(version integer PRIMARY KEY CHECK(version=1));
INSERT OR IGNORE INTO schema_version VALUES(1);
CREATE TABLE IF NOT EXISTS businesses(id text PRIMARY KEY CHECK(id=${owner}),name text NOT NULL,country text NOT NULL CHECK(country IN ('IE','GB')),currency text NOT NULL CHECK(currency IN ('EUR','GBP')),plan text NOT NULL DEFAULT 'solo' CHECK(plan IN ('solo','team')),created_at ${created});
CREATE TABLE IF NOT EXISTS memberships(business_id ${tenant},user_id text NOT NULL,role text NOT NULL CHECK(role IN ('owner','admin','crew')),PRIMARY KEY(business_id,user_id));
CREATE TABLE IF NOT EXISTS jobs(id text PRIMARY KEY,business_id ${tenant},customer text NOT NULL,email text NOT NULL DEFAULT '',title text NOT NULL,site text NOT NULL DEFAULT '',trade text NOT NULL,status text NOT NULL DEFAULT 'enquiry',assigned_to text,version integer NOT NULL DEFAULT 1,created_at ${created},published_quote_id text REFERENCES quotes(id),source_message_id text);
CREATE TABLE IF NOT EXISTS notes(id text PRIMARY KEY,business_id ${tenant},job_id text NOT NULL REFERENCES jobs(id),author_id text NOT NULL,body text NOT NULL,created_at ${created});
CREATE TABLE IF NOT EXISTS quotes(id text PRIMARY KEY,business_id ${tenant},job_id text NOT NULL REFERENCES jobs(id),version integer NOT NULL,lines text NOT NULL CHECK(json_valid(lines)),terms text NOT NULL,net integer NOT NULL,tax integer NOT NULL,total integer NOT NULL,currency text NOT NULL,status text NOT NULL DEFAULT 'draft',token_hash text UNIQUE,expires_at text,accepted_name text,accepted_at text,created_at ${created},UNIQUE(job_id,version));
CREATE TABLE IF NOT EXISTS actions(id text PRIMARY KEY,business_id ${tenant},job_id text REFERENCES jobs(id),kind text NOT NULL,payload text NOT NULL CHECK(json_valid(payload)),payload_hash text NOT NULL,status text NOT NULL DEFAULT 'awaiting_approval',approved_by text,expires_at text NOT NULL,result text CHECK(result IS NULL OR json_valid(result)),operation_id text NOT NULL,created_at ${created},UNIQUE(business_id,operation_id));
CREATE TABLE IF NOT EXISTS outbox(id text PRIMARY KEY,business_id ${tenant},action_id text NOT NULL REFERENCES actions(id),status text NOT NULL DEFAULT 'pending',attempts integer NOT NULL DEFAULT 0,created_at ${created},UNIQUE(action_id));
CREATE TABLE IF NOT EXISTS audit(id text PRIMARY KEY,business_id ${tenant},actor_id text NOT NULL,kind text NOT NULL,entity_id text NOT NULL,detail text NOT NULL DEFAULT '{}' CHECK(json_valid(detail)),created_at ${created});
CREATE TABLE IF NOT EXISTS memories(id text PRIMARY KEY,business_id ${tenant},kind text NOT NULL,body text NOT NULL,source text NOT NULL,confirmed_by text NOT NULL,version integer NOT NULL DEFAULT 1,created_at ${created});
CREATE TABLE IF NOT EXISTS connections(business_id ${tenant},provider text NOT NULL,encrypted_tokens text NOT NULL,external_id text,updated_at ${created},generation text NOT NULL DEFAULT (lower(hex(randomblob(16)))),PRIMARY KEY(business_id,provider));
CREATE TABLE IF NOT EXISTS usage_ledger(id text PRIMARY KEY,business_id ${tenant},operation_id text NOT NULL,units integer NOT NULL CHECK(units>=0),kind text NOT NULL CHECK(kind IN ('voice_seconds','ai_tasks')),created_at ${created},UNIQUE(business_id,operation_id));
CREATE TABLE IF NOT EXISTS subscriptions(business_id ${tenant} PRIMARY KEY,provider_event_at integer NOT NULL DEFAULT 0,status text NOT NULL,product_id text NOT NULL,expires_at text);
CREATE TABLE IF NOT EXISTS webhook_events(id text PRIMARY KEY,received_at ${created});
CREATE TABLE IF NOT EXISTS quote_access_tokens(token_hash text PRIMARY KEY,business_id ${tenant},quote_id text NOT NULL REFERENCES quotes(id));
CREATE TABLE IF NOT EXISTS assistant_tasks(id text PRIMARY KEY,business_id ${tenant},user_id text NOT NULL,operation_id text NOT NULL,input_hash text NOT NULL,state text NOT NULL CHECK(state IN ('running','succeeded','failed')),result text CHECK(result IS NULL OR json_valid(result)),created_at ${created},UNIQUE(business_id,operation_id));
CREATE TABLE IF NOT EXISTS oauth_pending(state_hash text PRIMARY KEY,business_id ${tenant},user_id text NOT NULL,verifier text NOT NULL,expires_at text NOT NULL);
CREATE INDEX IF NOT EXISTS jobs_business ON jobs(business_id,created_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS jobs_source_message ON jobs(business_id,source_message_id) WHERE source_message_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS actions_business ON actions(business_id,status);
`;
}
