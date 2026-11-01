CREATE TABLE IF NOT EXISTS assistant_tasks (id text PRIMARY KEY,business_id text NOT NULL REFERENCES businesses(id),user_id text NOT NULL,operation_id text NOT NULL,input_hash text NOT NULL,state text NOT NULL CHECK(state IN ('running','succeeded','failed')),result jsonb,created_at timestamptz NOT NULL DEFAULT now(),UNIQUE(business_id,operation_id));
ALTER TABLE assistant_tasks ENABLE ROW LEVEL SECURITY;
ALTER TABLE assistant_tasks FORCE ROW LEVEL SECURITY;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_policies WHERE tablename='assistant_tasks' AND policyname='business_isolation') THEN CREATE POLICY business_isolation ON assistant_tasks USING(business_id=current_setting('app.business_id',true)) WITH CHECK(business_id=current_setting('app.business_id',true)); END IF; END $$;
