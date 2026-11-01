-- Apply as migration owner. Runtime DATABASE_URL must use a separate non-owner role.
-- Worker transactions set app.business_id from a verified membership, never client claims.
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['jobs','notes','quotes','actions','outbox','audit','memories','connections','usage_ledger','subscriptions'] LOOP
  EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY',t);
  EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY',t);
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename=t AND policyname='business_isolation') THEN
   EXECUTE format('CREATE POLICY business_isolation ON %I USING (business_id = current_setting(''app.business_id'',true)) WITH CHECK (business_id = current_setting(''app.business_id'',true))',t);
  END IF;
 END LOOP;
END $$;
