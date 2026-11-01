CREATE TABLE IF NOT EXISTS oauth_pending (state_hash text PRIMARY KEY,business_id text NOT NULL REFERENCES businesses(id),user_id text NOT NULL,verifier text NOT NULL,expires_at timestamptz NOT NULL);
REVOKE ALL ON oauth_pending FROM PUBLIC;
ALTER TABLE jobs ADD COLUMN IF NOT EXISTS source_message_id text;
CREATE UNIQUE INDEX IF NOT EXISTS jobs_source_message ON jobs(business_id,source_message_id) WHERE source_message_id IS NOT NULL;
