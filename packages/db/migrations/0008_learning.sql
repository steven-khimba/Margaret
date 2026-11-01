
CREATE TABLE customers(id text PRIMARY KEY,business_id text NOT NULL REFERENCES businesses(id),name text NOT NULL,email text NOT NULL DEFAULT '',site text NOT NULL DEFAULT '',version integer NOT NULL DEFAULT 1,created_at timestamptz NOT NULL DEFAULT now(),UNIQUE(business_id,id));
ALTER TABLE jobs ADD COLUMN customer_id text;
ALTER TABLE jobs ADD COLUMN context_version integer NOT NULL DEFAULT 1;
CREATE UNIQUE INDEX jobs_business_identity ON jobs(business_id,id);
CREATE UNIQUE INDEX jobs_customer_identity ON jobs(business_id,id,customer_id);
CREATE TABLE learning_scopes(id text NOT NULL,business_id text NOT NULL REFERENCES businesses(id),customer_id text,job_id text,generation integer NOT NULL DEFAULT 1,PRIMARY KEY(business_id,id),FOREIGN KEY(business_id,customer_id) REFERENCES customers(business_id,id),FOREIGN KEY(business_id,job_id) REFERENCES jobs(business_id,id),CHECK((id='business' AND customer_id IS NULL AND job_id IS NULL) OR (customer_id IS NOT NULL AND (job_id IS NULL AND id='customer:'||customer_id OR job_id IS NOT NULL AND id LIKE 'job:'||job_id||':%'))));
ALTER TABLE memories ADD COLUMN scope_id text NOT NULL DEFAULT 'business';
ALTER TABLE memories ADD COLUMN status text NOT NULL DEFAULT 'confirmed' CHECK(status IN ('confirmed','learned','review','superseded','forgotten'));
ALTER TABLE memories ADD COLUMN category text NOT NULL DEFAULT 'other';
ALTER TABLE memories ADD COLUMN value text NOT NULL DEFAULT '';
ALTER TABLE memories ADD COLUMN evidence_count integer NOT NULL DEFAULT 0;
UPDATE memories SET status='review',source='legacy_review';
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
INSERT INTO customers(id,business_id,name,email,site) SELECT id,business_id,customer,email,site FROM jobs;
UPDATE jobs SET customer_id=id;
INSERT INTO learning_scopes(id,business_id) SELECT 'business',id FROM businesses;
ALTER TABLE notes ADD COLUMN customer_id text;
ALTER TABLE notes ADD COLUMN context_version integer NOT NULL DEFAULT 1;
UPDATE notes SET customer_id=(SELECT customer_id FROM jobs WHERE jobs.id=notes.job_id AND jobs.business_id=notes.business_id);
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
