-- Current PostgreSQL schema. Initialize an empty database; no upgrade history.
CREATE TABLE businesses (id text PRIMARY KEY, name text NOT NULL, country text NOT NULL CHECK(country IN ('IE','GB')), currency text NOT NULL CHECK(currency IN ('EUR','GBP')), plan text NOT NULL DEFAULT 'solo' CHECK(plan IN ('solo','team')), created_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE memberships (business_id text NOT NULL REFERENCES businesses(id), user_id text NOT NULL, role text NOT NULL CHECK(role IN ('owner','admin','crew')), PRIMARY KEY(business_id,user_id));
CREATE TABLE jobs (id text PRIMARY KEY, business_id text NOT NULL REFERENCES businesses(id), customer text NOT NULL, email text NOT NULL DEFAULT '', title text NOT NULL, site text NOT NULL DEFAULT '', trade text NOT NULL, status text NOT NULL DEFAULT 'enquiry', assigned_to text, version integer NOT NULL DEFAULT 1, created_at timestamptz NOT NULL DEFAULT now(),customer_id text,context_version integer NOT NULL DEFAULT 1,scheduled_at text,archived_at text,duration_minutes integer CHECK(duration_minutes BETWEEN 1 AND 1440),time_zone text NOT NULL DEFAULT 'Europe/Dublin',source_message_id text,published_quote_id text);
CREATE TABLE notes (id text PRIMARY KEY, business_id text NOT NULL REFERENCES businesses(id), job_id text NOT NULL REFERENCES jobs(id), author_id text NOT NULL, body text NOT NULL, created_at timestamptz NOT NULL DEFAULT now(),customer_id text,context_version integer NOT NULL DEFAULT 1,version integer NOT NULL DEFAULT 1 CHECK(version>0),status text NOT NULL DEFAULT 'active' CHECK(status IN ('active','archived')));
CREATE TABLE quotes (id text PRIMARY KEY, business_id text NOT NULL REFERENCES businesses(id), job_id text NOT NULL REFERENCES jobs(id), version integer NOT NULL, lines jsonb NOT NULL, terms text NOT NULL, net bigint NOT NULL, tax bigint NOT NULL, total bigint NOT NULL, currency text NOT NULL, status text NOT NULL DEFAULT 'draft', token_hash text UNIQUE, expires_at timestamptz, accepted_name text, accepted_at timestamptz, created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(job_id,version));
CREATE TABLE actions (id text PRIMARY KEY, business_id text NOT NULL REFERENCES businesses(id), job_id text REFERENCES jobs(id), kind text NOT NULL, payload jsonb NOT NULL, payload_hash text NOT NULL, status text NOT NULL DEFAULT 'awaiting_approval', approved_by text, expires_at timestamptz NOT NULL, result jsonb, operation_id text NOT NULL, created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(business_id,operation_id));
CREATE TABLE outbox (id text PRIMARY KEY, business_id text NOT NULL REFERENCES businesses(id), action_id text NOT NULL REFERENCES actions(id), status text NOT NULL DEFAULT 'pending', attempts integer NOT NULL DEFAULT 0, created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(action_id));
CREATE TABLE audit (id text PRIMARY KEY, business_id text NOT NULL REFERENCES businesses(id), actor_id text NOT NULL, kind text NOT NULL, entity_id text NOT NULL, detail jsonb NOT NULL DEFAULT '{}', created_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE memories (id text PRIMARY KEY, business_id text NOT NULL REFERENCES businesses(id), kind text NOT NULL, body text NOT NULL, source text NOT NULL, confirmed_by text NOT NULL, version integer NOT NULL DEFAULT 1, created_at timestamptz NOT NULL DEFAULT now(),scope_id text NOT NULL DEFAULT 'business',status text NOT NULL DEFAULT 'confirmed' CHECK(status IN ('confirmed','learned','review','superseded','forgotten')),category text NOT NULL DEFAULT 'other',value text NOT NULL DEFAULT '',evidence_count integer NOT NULL DEFAULT 0);
CREATE TABLE connections (business_id text NOT NULL REFERENCES businesses(id), provider text NOT NULL, encrypted_tokens text NOT NULL, external_id text, updated_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY(business_id,provider),generation text NOT NULL DEFAULT gen_random_uuid()::text);
CREATE TABLE usage_ledger (id text PRIMARY KEY, business_id text NOT NULL REFERENCES businesses(id), operation_id text NOT NULL, units integer NOT NULL CHECK(units>=0), kind text NOT NULL CHECK(kind IN ('voice_seconds','ai_tasks')), created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(business_id,operation_id));
CREATE TABLE subscriptions (business_id text PRIMARY KEY REFERENCES businesses(id), provider_event_at bigint NOT NULL DEFAULT 0, status text NOT NULL, product_id text NOT NULL, expires_at timestamptz);
CREATE TABLE webhook_events (id text PRIMARY KEY, received_at timestamptz NOT NULL DEFAULT now());
CREATE INDEX jobs_business ON jobs(business_id,created_at DESC);
CREATE UNIQUE INDEX jobs_source_message ON jobs(business_id,source_message_id) WHERE source_message_id IS NOT NULL;
CREATE INDEX actions_business ON actions(business_id,status);
CREATE INDEX memories_search ON memories USING gin(to_tsvector('english',body));

-- Initialize as schema owner. Runtime DATABASE_URL must use a separate non-owner role.
-- Worker transactions set app.business_id from a verified membership, never client claims.
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['jobs','notes','quotes','actions','outbox','audit','memories','connections','usage_ledger','subscriptions'] LOOP
  EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY',t);
  EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY',t);
   EXECUTE format('CREATE POLICY business_isolation ON %I USING (business_id = current_setting(''app.business_id'',true)) WITH CHECK (business_id = current_setting(''app.business_id'',true))',t);
 END LOOP;
END $$;

CREATE TABLE quote_access_tokens (token_hash text PRIMARY KEY, business_id text NOT NULL REFERENCES businesses(id), quote_id text NOT NULL REFERENCES quotes(id));
REVOKE ALL ON quote_access_tokens FROM PUBLIC;
ALTER TABLE jobs ADD CONSTRAINT jobs_published_quote_fk FOREIGN KEY(published_quote_id) REFERENCES quotes(id);
CREATE FUNCTION public_quote(token text) RETURNS TABLE(id text, version integer, lines jsonb, terms text, total bigint, currency text, status text) LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE b text; BEGIN
 SELECT t.business_id INTO b FROM quote_access_tokens t WHERE t.token_hash=token;
 IF b IS NULL THEN RETURN; END IF;
 PERFORM set_config('app.business_id',b,true);
 RETURN QUERY SELECT q.id,q.version,q.lines,q.terms,q.total,q.currency,q.status
 FROM quotes q JOIN jobs j ON j.id=q.job_id AND j.business_id=q.business_id
 WHERE q.token_hash=token AND q.business_id=b AND j.published_quote_id=q.id AND j.status<>'cancelled'
  AND q.expires_at>now() AND q.status IN ('approved','accepted');
END $$;
CREATE FUNCTION accept_public_quote(token text, signer text) RETURNS TABLE(accepted boolean) LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE q quotes%ROWTYPE; j jobs%ROWTYPE; b text; BEGIN
 SELECT t.business_id INTO b FROM quote_access_tokens t WHERE t.token_hash=token;
 IF b IS NULL THEN RETURN QUERY SELECT false; RETURN; END IF;
 PERFORM set_config('app.business_id',b,true);
 -- Every quote lifecycle writer locks the job before actions or quotes.
 SELECT job.* INTO j FROM jobs job JOIN quotes quote ON quote.job_id=job.id AND quote.business_id=job.business_id
  WHERE quote.token_hash=token AND quote.business_id=b FOR UPDATE OF job;
 IF j.id IS NULL OR j.status='cancelled' THEN RETURN QUERY SELECT false; RETURN; END IF;
 SELECT * INTO q FROM quotes WHERE token_hash=token AND business_id=b FOR UPDATE;
 IF q.id IS NULL OR q.id IS DISTINCT FROM j.published_quote_id OR q.expires_at IS NULL OR q.expires_at<=now() THEN
  RETURN QUERY SELECT false; RETURN;
 END IF;
 IF q.status='accepted' AND j.status IN ('accepted','in_progress','completed') THEN RETURN QUERY SELECT true; RETURN; END IF;
 IF q.status<>'approved' OR j.status<>'quoted' THEN RETURN QUERY SELECT false; RETURN; END IF;
 UPDATE jobs SET status='accepted',version=jobs.version+1 WHERE jobs.id=j.id AND jobs.business_id=b;
 UPDATE quotes SET status='accepted',accepted_name=signer,accepted_at=now() WHERE quotes.id=q.id AND quotes.business_id=b;
 INSERT INTO audit(id,business_id,actor_id,kind,entity_id) VALUES(gen_random_uuid()::text,b,'quote_recipient','quote.accepted',q.id);
 RETURN QUERY SELECT true;
END $$;
REVOKE ALL ON FUNCTION public_quote(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION accept_public_quote(text,text) FROM PUBLIC;

CREATE TABLE assistant_tasks (id text PRIMARY KEY,business_id text NOT NULL REFERENCES businesses(id),user_id text NOT NULL,operation_id text NOT NULL,input_hash text NOT NULL,state text NOT NULL CHECK(state IN ('running','succeeded','failed')),result jsonb,created_at timestamptz NOT NULL DEFAULT now(),UNIQUE(business_id,operation_id));
ALTER TABLE assistant_tasks ENABLE ROW LEVEL SECURITY;
ALTER TABLE assistant_tasks FORCE ROW LEVEL SECURITY;
CREATE POLICY business_isolation ON assistant_tasks USING(business_id=current_setting('app.business_id',true)) WITH CHECK(business_id=current_setting('app.business_id',true));

CREATE TABLE oauth_pending (state_hash text PRIMARY KEY,business_id text NOT NULL REFERENCES businesses(id),user_id text NOT NULL,verifier text NOT NULL,expires_at timestamptz NOT NULL,client text NOT NULL DEFAULT 'web' CHECK(client IN ('web','ios')),browser_started integer NOT NULL DEFAULT 1 CHECK(browser_started IN (0,1)));
REVOKE ALL ON oauth_pending FROM PUBLIC;


CREATE TABLE customers(id text PRIMARY KEY,business_id text NOT NULL REFERENCES businesses(id),name text NOT NULL,email text NOT NULL DEFAULT '',phone text NOT NULL DEFAULT '',site text NOT NULL DEFAULT '',version integer NOT NULL DEFAULT 1,created_at timestamptz NOT NULL DEFAULT now(),UNIQUE(business_id,id));
CREATE UNIQUE INDEX jobs_business_identity ON jobs(business_id,id);
CREATE UNIQUE INDEX jobs_customer_identity ON jobs(business_id,id,customer_id);
CREATE TABLE learning_scopes(id text NOT NULL,business_id text NOT NULL REFERENCES businesses(id),customer_id text,job_id text,generation integer NOT NULL DEFAULT 1,PRIMARY KEY(business_id,id),FOREIGN KEY(business_id,customer_id) REFERENCES customers(business_id,id),FOREIGN KEY(business_id,job_id) REFERENCES jobs(business_id,id),CHECK((id='business' AND customer_id IS NULL AND job_id IS NULL) OR (customer_id IS NOT NULL AND (job_id IS NULL AND id='customer:'||customer_id OR job_id IS NOT NULL AND id LIKE 'job:'||job_id||':%'))));
CREATE UNIQUE INDEX memories_business_id ON memories(business_id,id);
CREATE TABLE learning_settings(business_id text NOT NULL REFERENCES businesses(id) PRIMARY KEY,enabled integer NOT NULL DEFAULT 0 CHECK(enabled IN (0,1)),generation integer NOT NULL DEFAULT 1);
CREATE TABLE conversations(id text PRIMARY KEY,business_id text NOT NULL REFERENCES businesses(id),owner_id text NOT NULL,scope_id text NOT NULL,scope_generation integer NOT NULL,channel text NOT NULL CHECK(channel IN ('text','voice')),excluded integer NOT NULL DEFAULT 0 CHECK(excluded IN (0,1)),complete integer NOT NULL DEFAULT 1 CHECK(complete IN (0,1)),version integer NOT NULL DEFAULT 1,created_at timestamptz NOT NULL DEFAULT now(),UNIQUE(business_id,id),FOREIGN KEY(business_id,scope_id) REFERENCES learning_scopes(business_id,id));
CREATE TABLE conversation_items(id text PRIMARY KEY,business_id text NOT NULL REFERENCES businesses(id),conversation_id text NOT NULL,event_key text NOT NULL,speaker text NOT NULL CHECK(speaker IN ('owner','assistant')),body text NOT NULL,start_ms integer,end_ms integer,created_at timestamptz NOT NULL DEFAULT now(),UNIQUE(business_id,conversation_id,event_key),FOREIGN KEY(business_id,conversation_id) REFERENCES conversations(business_id,id) ON DELETE CASCADE);
CREATE TABLE learning_sources(id text PRIMARY KEY,business_id text NOT NULL REFERENCES businesses(id),owner_id text NOT NULL,scope_id text NOT NULL,scope_generation integer NOT NULL,source_key text NOT NULL,group_key text NOT NULL,conversation_id text,job_id text,body text NOT NULL,version integer NOT NULL DEFAULT 1,created_at timestamptz NOT NULL DEFAULT now(),UNIQUE(business_id,source_key),UNIQUE(business_id,id),FOREIGN KEY(business_id,scope_id) REFERENCES learning_scopes(business_id,id),FOREIGN KEY(business_id,conversation_id) REFERENCES conversations(business_id,id) ON DELETE CASCADE);
CREATE TABLE learning_jobs(id text PRIMARY KEY,business_id text NOT NULL REFERENCES businesses(id),source_id text NOT NULL,source_version integer NOT NULL,settings_generation integer NOT NULL,state text NOT NULL DEFAULT 'pending' CHECK(state IN ('pending','running','done','failed','cancelled')),attempts integer NOT NULL DEFAULT 0,due_at text NOT NULL,lease_until text,created_at timestamptz NOT NULL DEFAULT now(),UNIQUE(business_id,source_id,source_version),FOREIGN KEY(business_id,source_id) REFERENCES learning_sources(business_id,id) ON DELETE CASCADE);
CREATE TABLE learning_evidence(business_id text NOT NULL REFERENCES businesses(id),memory_id text NOT NULL,source_id text NOT NULL,group_key text NOT NULL,explicit integer NOT NULL CHECK(explicit IN (0,1)),PRIMARY KEY(business_id,memory_id,source_id),FOREIGN KEY(business_id,memory_id) REFERENCES memories(business_id,id) ON DELETE CASCADE,FOREIGN KEY(business_id,source_id) REFERENCES learning_sources(business_id,id) ON DELETE CASCADE);
CREATE TABLE learning_usage(business_id text NOT NULL REFERENCES businesses(id),month text NOT NULL,attempt_id text NOT NULL,PRIMARY KEY(business_id,attempt_id));
CREATE TABLE memory_suppressions(business_id text NOT NULL REFERENCES businesses(id),scope_id text NOT NULL,category text NOT NULL,value text NOT NULL,created_at timestamptz NOT NULL DEFAULT now(),PRIMARY KEY(business_id,scope_id,category,value));
CREATE TABLE generated_drafts(id text PRIMARY KEY,business_id text NOT NULL REFERENCES businesses(id),owner_id text NOT NULL,scope_id text NOT NULL,scope_generation integer NOT NULL,operation_id text NOT NULL,input_hash text NOT NULL,state text NOT NULL CHECK(state IN ('running','succeeded','failed')),body text NOT NULL DEFAULT '',memory_versions text NOT NULL DEFAULT '[]',created_at timestamptz NOT NULL DEFAULT now(),UNIQUE(business_id,operation_id),FOREIGN KEY(business_id,scope_id) REFERENCES learning_scopes(business_id,id));
CREATE INDEX learning_jobs_due ON learning_jobs(business_id,state,due_at);
CREATE INDEX memories_scope ON memories(business_id,scope_id,status);
ALTER TABLE notes ADD CONSTRAINT notes_customer_fk FOREIGN KEY(business_id,customer_id) REFERENCES customers(business_id,id);


ALTER TABLE jobs ADD CONSTRAINT jobs_customer_fk FOREIGN KEY(business_id,customer_id) REFERENCES customers(business_id,id);
CREATE FUNCTION ensure_job_customer() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
 IF NEW.customer_id IS NULL THEN
 INSERT INTO customers(id,business_id,name,email,site) VALUES(NEW.id,NEW.business_id,NEW.customer,NEW.email,NEW.site);
 NEW.customer_id=NEW.id;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER jobs_customer_before BEFORE INSERT ON jobs FOR EACH ROW EXECUTE FUNCTION ensure_job_customer();
ALTER TABLE customers ENABLE ROW LEVEL SECURITY;
ALTER TABLE customers FORCE ROW LEVEL SECURITY;
CREATE POLICY business_isolation ON customers USING(business_id=current_setting('app.business_id',true)) WITH CHECK(business_id=current_setting('app.business_id',true));
ALTER TABLE learning_scopes ENABLE ROW LEVEL SECURITY;
ALTER TABLE learning_scopes FORCE ROW LEVEL SECURITY;
CREATE POLICY business_isolation ON learning_scopes USING(business_id=current_setting('app.business_id',true)) WITH CHECK(business_id=current_setting('app.business_id',true));
ALTER TABLE learning_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE learning_settings FORCE ROW LEVEL SECURITY;
CREATE POLICY business_isolation ON learning_settings USING(business_id=current_setting('app.business_id',true)) WITH CHECK(business_id=current_setting('app.business_id',true));
ALTER TABLE conversations ENABLE ROW LEVEL SECURITY;
ALTER TABLE conversations FORCE ROW LEVEL SECURITY;
CREATE POLICY business_isolation ON conversations USING(business_id=current_setting('app.business_id',true)) WITH CHECK(business_id=current_setting('app.business_id',true));
ALTER TABLE conversation_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE conversation_items FORCE ROW LEVEL SECURITY;
CREATE POLICY business_isolation ON conversation_items USING(business_id=current_setting('app.business_id',true)) WITH CHECK(business_id=current_setting('app.business_id',true));
ALTER TABLE learning_sources ENABLE ROW LEVEL SECURITY;
ALTER TABLE learning_sources FORCE ROW LEVEL SECURITY;
CREATE POLICY business_isolation ON learning_sources USING(business_id=current_setting('app.business_id',true)) WITH CHECK(business_id=current_setting('app.business_id',true));
ALTER TABLE learning_jobs ENABLE ROW LEVEL SECURITY;
ALTER TABLE learning_jobs FORCE ROW LEVEL SECURITY;
CREATE POLICY business_isolation ON learning_jobs USING(business_id=current_setting('app.business_id',true)) WITH CHECK(business_id=current_setting('app.business_id',true));
ALTER TABLE learning_evidence ENABLE ROW LEVEL SECURITY;
ALTER TABLE learning_evidence FORCE ROW LEVEL SECURITY;
CREATE POLICY business_isolation ON learning_evidence USING(business_id=current_setting('app.business_id',true)) WITH CHECK(business_id=current_setting('app.business_id',true));
ALTER TABLE learning_usage ENABLE ROW LEVEL SECURITY;
ALTER TABLE learning_usage FORCE ROW LEVEL SECURITY;
CREATE POLICY business_isolation ON learning_usage USING(business_id=current_setting('app.business_id',true)) WITH CHECK(business_id=current_setting('app.business_id',true));
ALTER TABLE memory_suppressions ENABLE ROW LEVEL SECURITY;
ALTER TABLE memory_suppressions FORCE ROW LEVEL SECURITY;
CREATE POLICY business_isolation ON memory_suppressions USING(business_id=current_setting('app.business_id',true)) WITH CHECK(business_id=current_setting('app.business_id',true));
ALTER TABLE generated_drafts ENABLE ROW LEVEL SECURITY;
ALTER TABLE generated_drafts FORCE ROW LEVEL SECURITY;
CREATE POLICY business_isolation ON generated_drafts USING(business_id=current_setting('app.business_id',true)) WITH CHECK(business_id=current_setting('app.business_id',true));

ALTER TABLE memories ADD CONSTRAINT memory_scope_fk FOREIGN KEY(business_id,scope_id) REFERENCES learning_scopes(business_id,id);
CREATE FUNCTION validate_learning_scope() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
 IF NEW.job_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM jobs WHERE business_id=NEW.business_id AND id=NEW.job_id AND customer_id=NEW.customer_id) THEN
 RAISE EXCEPTION 'Job customer scope mismatch';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER learning_scope_validate BEFORE INSERT OR UPDATE OF customer_id,job_id ON learning_scopes FOR EACH ROW EXECUTE FUNCTION validate_learning_scope();

CREATE FUNCTION ensure_note_context() RETURNS trigger LANGUAGE plpgsql AS $$ DECLARE current_customer text; current_version integer; BEGIN
 SELECT customer_id,context_version INTO current_customer,current_version FROM jobs WHERE business_id=NEW.business_id AND id=NEW.job_id;
 IF NEW.customer_id IS NULL THEN NEW.customer_id=current_customer; NEW.context_version=current_version; END IF;
 IF NEW.customer_id IS DISTINCT FROM current_customer OR NEW.context_version IS DISTINCT FROM current_version THEN RAISE EXCEPTION 'Note context mismatch'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER note_context_insert BEFORE INSERT ON notes FOR EACH ROW EXECUTE FUNCTION ensure_note_context();

CREATE TRIGGER note_context_update BEFORE UPDATE OF job_id,customer_id,context_version,business_id ON notes FOR EACH ROW EXECUTE FUNCTION ensure_note_context();


CREATE TABLE document_profiles(business_id text NOT NULL REFERENCES businesses(id) PRIMARY KEY,version integer NOT NULL,payload jsonb NOT NULL);
CREATE TABLE document_template_versions(id text PRIMARY KEY,business_id text NOT NULL REFERENCES businesses(id),version integer NOT NULL,parent_id text,base_id text NOT NULL,customized integer NOT NULL CHECK(customized IN (0,1)),payload jsonb NOT NULL,content_hash text NOT NULL,operation_id text NOT NULL,input_hash text NOT NULL,created_by text NOT NULL,created_at timestamptz NOT NULL DEFAULT now(),UNIQUE(business_id,id),UNIQUE(business_id,version),UNIQUE(business_id,operation_id),FOREIGN KEY(business_id,parent_id) REFERENCES document_template_versions(business_id,id));
CREATE TABLE document_template_preferences(business_id text NOT NULL REFERENCES businesses(id) PRIMARY KEY,version integer NOT NULL,template_id text,confirmed integer NOT NULL CHECK(confirmed IN (0,1)),FOREIGN KEY(business_id,template_id) REFERENCES document_template_versions(business_id,id));
CREATE TABLE document_assets(id text PRIMARY KEY,business_id text NOT NULL REFERENCES businesses(id),job_id text,customer_id text,context_version integer,purpose text NOT NULL CHECK(purpose IN ('photo','logo')),width integer NOT NULL,height integer NOT NULL,content_hash text NOT NULL,data_base64 text NOT NULL,operation_id text NOT NULL,input_hash text NOT NULL,created_by text NOT NULL,created_at timestamptz NOT NULL DEFAULT now(),UNIQUE(business_id,id),UNIQUE(business_id,operation_id),CHECK((purpose='logo' AND job_id IS NULL AND customer_id IS NULL AND context_version IS NULL) OR (purpose='photo' AND job_id IS NOT NULL AND customer_id IS NOT NULL AND context_version IS NOT NULL)),FOREIGN KEY(business_id,job_id) REFERENCES jobs(business_id,id),FOREIGN KEY(business_id,customer_id) REFERENCES customers(business_id,id));
CREATE TABLE commercial_documents(id text PRIMARY KEY,business_id text NOT NULL REFERENCES businesses(id),job_id text NOT NULL,customer_id text NOT NULL,context_version integer NOT NULL,kind text NOT NULL CHECK(kind IN ('estimate','quote','invoice','credit_note')),version integer NOT NULL,status text NOT NULL DEFAULT 'draft' CHECK(status IN ('draft','approved')),payload jsonb NOT NULL,content_hash text NOT NULL,net integer NOT NULL,tax integer NOT NULL,total integer NOT NULL,currency text NOT NULL,customer_name text NOT NULL,job_title text NOT NULL,number text,approved_at text,approved_by text,source_invoice_id text,created_by text NOT NULL,created_at timestamptz NOT NULL DEFAULT now(),UNIQUE(business_id,id),UNIQUE(business_id,number),FOREIGN KEY(business_id,job_id) REFERENCES jobs(business_id,id),FOREIGN KEY(business_id,customer_id) REFERENCES customers(business_id,id),FOREIGN KEY(business_id,source_invoice_id) REFERENCES commercial_documents(business_id,id));
CREATE UNIQUE INDEX single_full_credit ON commercial_documents(business_id,source_invoice_id) WHERE kind='credit_note' AND status='approved';
CREATE TABLE commercial_document_versions(business_id text NOT NULL REFERENCES businesses(id),document_id text NOT NULL,version integer NOT NULL,payload jsonb NOT NULL,content_hash text NOT NULL,operation_id text NOT NULL,input_hash text NOT NULL,created_by text NOT NULL,created_at timestamptz NOT NULL DEFAULT now(),PRIMARY KEY(business_id,document_id,version),UNIQUE(business_id,operation_id),FOREIGN KEY(business_id,document_id) REFERENCES commercial_documents(business_id,id));
CREATE TABLE commercial_document_files(business_id text NOT NULL REFERENCES businesses(id),document_id text NOT NULL,version integer NOT NULL,content_hash text NOT NULL,pdf_hash text NOT NULL,payload jsonb NOT NULL,data_base64 text NOT NULL,created_at timestamptz NOT NULL DEFAULT now(),PRIMARY KEY(business_id,document_id),FOREIGN KEY(business_id,document_id,version) REFERENCES commercial_document_versions(business_id,document_id,version));
CREATE TABLE commercial_document_counters(business_id text NOT NULL REFERENCES businesses(id),kind text NOT NULL,next_number integer NOT NULL,PRIMARY KEY(business_id,kind));
CREATE TABLE document_photo_references(business_id text NOT NULL REFERENCES businesses(id),document_id text NOT NULL,version integer NOT NULL,asset_id text NOT NULL,PRIMARY KEY(business_id,document_id,version,asset_id),FOREIGN KEY(business_id,document_id,version) REFERENCES commercial_document_versions(business_id,document_id,version),FOREIGN KEY(business_id,asset_id) REFERENCES document_assets(business_id,id));
CREATE TABLE document_logo_references(business_id text NOT NULL REFERENCES businesses(id),template_id text NOT NULL,asset_id text NOT NULL,PRIMARY KEY(business_id,template_id,asset_id),FOREIGN KEY(business_id,template_id) REFERENCES document_template_versions(business_id,id),FOREIGN KEY(business_id,asset_id) REFERENCES document_assets(business_id,id));
CREATE INDEX commercial_documents_list ON commercial_documents(business_id,created_at DESC,id);

CREATE FUNCTION deny_document_mutation() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'Immutable document record'; END; $$;
CREATE TRIGGER template_versions_immutable BEFORE UPDATE OR DELETE ON document_template_versions FOR EACH ROW EXECUTE FUNCTION deny_document_mutation();
CREATE TRIGGER document_versions_immutable BEFORE UPDATE OR DELETE ON commercial_document_versions FOR EACH ROW EXECUTE FUNCTION deny_document_mutation();
CREATE TRIGGER document_files_immutable BEFORE UPDATE OR DELETE ON commercial_document_files FOR EACH ROW EXECUTE FUNCTION deny_document_mutation();
CREATE TRIGGER document_assets_immutable BEFORE UPDATE ON document_assets FOR EACH ROW EXECUTE FUNCTION deny_document_mutation();
CREATE TRIGGER approved_document_immutable BEFORE UPDATE OR DELETE ON commercial_documents FOR EACH ROW WHEN (OLD.status='approved') EXECUTE FUNCTION deny_document_mutation();
CREATE FUNCTION enforce_document_approval() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
 IF TG_OP='INSERT' AND NEW.status<>'draft' THEN RAISE EXCEPTION 'Document must start as draft'; END IF;
 IF TG_OP='UPDATE' AND NEW.status='approved' AND NOT EXISTS(SELECT 1 FROM commercial_document_files f WHERE f.business_id=NEW.business_id AND f.document_id=NEW.id AND f.version=NEW.version AND f.content_hash=NEW.content_hash) THEN RAISE EXCEPTION 'Approval requires matching PDF'; END IF;
 RETURN NEW;
END; $$;
CREATE TRIGGER document_approval BEFORE INSERT OR UPDATE ON commercial_documents FOR EACH ROW EXECUTE FUNCTION enforce_document_approval();
ALTER TABLE document_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE document_profiles FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant ON document_profiles USING (business_id=current_setting('app.business_id',true)) WITH CHECK (business_id=current_setting('app.business_id',true));
ALTER TABLE document_template_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE document_template_versions FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant ON document_template_versions USING (business_id=current_setting('app.business_id',true)) WITH CHECK (business_id=current_setting('app.business_id',true));
ALTER TABLE document_template_preferences ENABLE ROW LEVEL SECURITY;
ALTER TABLE document_template_preferences FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant ON document_template_preferences USING (business_id=current_setting('app.business_id',true)) WITH CHECK (business_id=current_setting('app.business_id',true));
ALTER TABLE document_assets ENABLE ROW LEVEL SECURITY;
ALTER TABLE document_assets FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant ON document_assets USING (business_id=current_setting('app.business_id',true)) WITH CHECK (business_id=current_setting('app.business_id',true));
ALTER TABLE commercial_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE commercial_documents FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant ON commercial_documents USING (business_id=current_setting('app.business_id',true)) WITH CHECK (business_id=current_setting('app.business_id',true));
ALTER TABLE commercial_document_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE commercial_document_versions FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant ON commercial_document_versions USING (business_id=current_setting('app.business_id',true)) WITH CHECK (business_id=current_setting('app.business_id',true));
ALTER TABLE commercial_document_files ENABLE ROW LEVEL SECURITY;
ALTER TABLE commercial_document_files FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant ON commercial_document_files USING (business_id=current_setting('app.business_id',true)) WITH CHECK (business_id=current_setting('app.business_id',true));
ALTER TABLE commercial_document_counters ENABLE ROW LEVEL SECURITY;
ALTER TABLE commercial_document_counters FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant ON commercial_document_counters USING (business_id=current_setting('app.business_id',true)) WITH CHECK (business_id=current_setting('app.business_id',true));
ALTER TABLE document_photo_references ENABLE ROW LEVEL SECURITY;
ALTER TABLE document_photo_references FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant ON document_photo_references USING (business_id=current_setting('app.business_id',true)) WITH CHECK (business_id=current_setting('app.business_id',true));
ALTER TABLE document_logo_references ENABLE ROW LEVEL SECURITY;
ALTER TABLE document_logo_references FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant ON document_logo_references USING (business_id=current_setting('app.business_id',true)) WITH CHECK (business_id=current_setting('app.business_id',true));

CREATE UNIQUE INDEX IF NOT EXISTS notes_business_identity ON notes(business_id,id);
CREATE TABLE IF NOT EXISTS note_files(id text PRIMARY KEY,business_id text NOT NULL REFERENCES businesses(id),note_id text NOT NULL,position integer NOT NULL CHECK(position BETWEEN 0 AND 4),name text NOT NULL,content_type text NOT NULL,byte_count integer NOT NULL CHECK(byte_count BETWEEN 1 AND 5242880),content_hash text NOT NULL,UNIQUE(business_id,id),FOREIGN KEY(business_id,note_id) REFERENCES notes(business_id,id));
CREATE TABLE IF NOT EXISTS note_file_chunks(business_id text NOT NULL REFERENCES businesses(id),file_id text NOT NULL,position integer NOT NULL CHECK(position>=0),data_base64 text NOT NULL,PRIMARY KEY(business_id,file_id,position),FOREIGN KEY(business_id,file_id) REFERENCES note_files(business_id,id));
ALTER TABLE note_files ENABLE ROW LEVEL SECURITY;
ALTER TABLE note_files FORCE ROW LEVEL SECURITY;
ALTER TABLE note_file_chunks ENABLE ROW LEVEL SECURITY;
ALTER TABLE note_file_chunks FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS tenant ON note_files;
CREATE POLICY tenant ON note_files USING (business_id=current_setting('app.business_id',true)) WITH CHECK (business_id=current_setting('app.business_id',true));
DROP POLICY IF EXISTS tenant ON note_file_chunks;
CREATE POLICY tenant ON note_file_chunks USING (business_id=current_setting('app.business_id',true)) WITH CHECK (business_id=current_setting('app.business_id',true));
