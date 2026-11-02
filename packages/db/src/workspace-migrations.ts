// Explicit forward migrations for existing private SQLite workspaces.
export function learningMigration(businessId: string): string {
  const owner = "'" + businessId.replaceAll("'", "''") + "'";
  const tenant = `text NOT NULL REFERENCES businesses(id) CHECK(business_id=${owner})`;
  return `
CREATE TABLE customers(id text PRIMARY KEY,business_id ${tenant},name text NOT NULL,email text NOT NULL DEFAULT '',site text NOT NULL DEFAULT '',version integer NOT NULL DEFAULT 1,created_at text NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),UNIQUE(business_id,id));
ALTER TABLE jobs ADD COLUMN customer_id text;
ALTER TABLE jobs ADD COLUMN context_version integer NOT NULL DEFAULT 1;
CREATE UNIQUE INDEX jobs_business_identity ON jobs(business_id,id);
CREATE UNIQUE INDEX jobs_customer_identity ON jobs(business_id,id,customer_id);
CREATE TABLE learning_scopes(id text NOT NULL,business_id ${tenant},customer_id text,job_id text,generation integer NOT NULL DEFAULT 1,PRIMARY KEY(business_id,id),FOREIGN KEY(business_id,customer_id) REFERENCES customers(business_id,id),FOREIGN KEY(business_id,job_id) REFERENCES jobs(business_id,id),CHECK((id='business' AND customer_id IS NULL AND job_id IS NULL) OR (customer_id IS NOT NULL AND (job_id IS NULL AND id='customer:'||customer_id OR job_id IS NOT NULL AND id LIKE 'job:'||job_id||':%'))));
ALTER TABLE memories ADD COLUMN scope_id text NOT NULL DEFAULT 'business';
ALTER TABLE memories ADD COLUMN status text NOT NULL DEFAULT 'confirmed' CHECK(status IN ('confirmed','learned','review','superseded','forgotten'));
ALTER TABLE memories ADD COLUMN category text NOT NULL DEFAULT 'other';
ALTER TABLE memories ADD COLUMN value text NOT NULL DEFAULT '';
ALTER TABLE memories ADD COLUMN evidence_count integer NOT NULL DEFAULT 0;
UPDATE memories SET status='review',source='legacy_review';
CREATE UNIQUE INDEX memories_business_id ON memories(business_id,id);
CREATE TABLE learning_settings(business_id ${tenant} PRIMARY KEY,enabled integer NOT NULL DEFAULT 0 CHECK(enabled IN (0,1)),generation integer NOT NULL DEFAULT 1);
CREATE TABLE conversations(id text PRIMARY KEY,business_id ${tenant},owner_id text NOT NULL,scope_id text NOT NULL,scope_generation integer NOT NULL,channel text NOT NULL CHECK(channel IN ('text','voice')),excluded integer NOT NULL DEFAULT 0 CHECK(excluded IN (0,1)),complete integer NOT NULL DEFAULT 1 CHECK(complete IN (0,1)),version integer NOT NULL DEFAULT 1,created_at text NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),UNIQUE(business_id,id),FOREIGN KEY(business_id,scope_id) REFERENCES learning_scopes(business_id,id));
CREATE TABLE conversation_items(id text PRIMARY KEY,business_id ${tenant},conversation_id text NOT NULL,event_key text NOT NULL,speaker text NOT NULL CHECK(speaker IN ('owner','assistant')),body text NOT NULL,start_ms integer,end_ms integer,created_at text NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),UNIQUE(business_id,conversation_id,event_key),FOREIGN KEY(business_id,conversation_id) REFERENCES conversations(business_id,id) ON DELETE CASCADE);
CREATE TABLE learning_sources(id text PRIMARY KEY,business_id ${tenant},owner_id text NOT NULL,scope_id text NOT NULL,scope_generation integer NOT NULL,source_key text NOT NULL,group_key text NOT NULL,conversation_id text,job_id text,body text NOT NULL,version integer NOT NULL DEFAULT 1,created_at text NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),UNIQUE(business_id,source_key),UNIQUE(business_id,id),FOREIGN KEY(business_id,scope_id) REFERENCES learning_scopes(business_id,id),FOREIGN KEY(business_id,conversation_id) REFERENCES conversations(business_id,id) ON DELETE CASCADE);
CREATE TABLE learning_jobs(id text PRIMARY KEY,business_id ${tenant},source_id text NOT NULL,source_version integer NOT NULL,settings_generation integer NOT NULL,state text NOT NULL DEFAULT 'pending' CHECK(state IN ('pending','running','done','failed','cancelled')),attempts integer NOT NULL DEFAULT 0,due_at text NOT NULL,lease_until text,created_at text NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),UNIQUE(business_id,source_id,source_version),FOREIGN KEY(business_id,source_id) REFERENCES learning_sources(business_id,id) ON DELETE CASCADE);
CREATE TABLE learning_evidence(business_id ${tenant},memory_id text NOT NULL,source_id text NOT NULL,group_key text NOT NULL,explicit integer NOT NULL CHECK(explicit IN (0,1)),PRIMARY KEY(business_id,memory_id,source_id),FOREIGN KEY(business_id,memory_id) REFERENCES memories(business_id,id) ON DELETE CASCADE,FOREIGN KEY(business_id,source_id) REFERENCES learning_sources(business_id,id) ON DELETE CASCADE);
CREATE TABLE learning_usage(business_id ${tenant},month text NOT NULL,attempt_id text NOT NULL,PRIMARY KEY(business_id,attempt_id));
CREATE TABLE memory_suppressions(business_id ${tenant},scope_id text NOT NULL,category text NOT NULL,value text NOT NULL,created_at text NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),PRIMARY KEY(business_id,scope_id,category,value));
CREATE TABLE generated_drafts(id text PRIMARY KEY,business_id ${tenant},owner_id text NOT NULL,scope_id text NOT NULL,scope_generation integer NOT NULL,operation_id text NOT NULL,input_hash text NOT NULL,state text NOT NULL CHECK(state IN ('running','succeeded','failed')),body text NOT NULL DEFAULT '',memory_versions text NOT NULL DEFAULT '[]',created_at text NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),UNIQUE(business_id,operation_id),FOREIGN KEY(business_id,scope_id) REFERENCES learning_scopes(business_id,id));
CREATE INDEX learning_jobs_due ON learning_jobs(business_id,state,due_at);
CREATE INDEX memories_scope ON memories(business_id,scope_id,status);
INSERT INTO customers(id,business_id,name,email,site) SELECT id,business_id,customer,email,site FROM jobs;
UPDATE jobs SET customer_id=id;
INSERT INTO learning_scopes(id,business_id) SELECT 'business',id FROM businesses;

ALTER TABLE notes ADD COLUMN customer_id text;
ALTER TABLE notes ADD COLUMN context_version integer NOT NULL DEFAULT 1;
UPDATE notes SET customer_id=(SELECT customer_id FROM jobs WHERE jobs.id=notes.job_id AND jobs.business_id=notes.business_id);
CREATE TRIGGER note_context_insert AFTER INSERT ON notes WHEN NEW.customer_id IS NULL BEGIN
 UPDATE notes SET customer_id=(SELECT customer_id FROM jobs WHERE business_id=NEW.business_id AND id=NEW.job_id),context_version=(SELECT context_version FROM jobs WHERE business_id=NEW.business_id AND id=NEW.job_id) WHERE id=NEW.id;
END;
CREATE TRIGGER note_context_validate_insert BEFORE INSERT ON notes WHEN NEW.customer_id IS NOT NULL BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM jobs WHERE business_id=NEW.business_id AND id=NEW.job_id AND customer_id=NEW.customer_id AND context_version=NEW.context_version) THEN RAISE(ABORT,'Note context mismatch') END;
END;
CREATE TRIGGER note_context_validate_update BEFORE UPDATE OF job_id,customer_id,context_version,business_id ON notes BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM jobs WHERE business_id=NEW.business_id AND id=NEW.job_id AND customer_id=NEW.customer_id AND context_version=NEW.context_version) THEN RAISE(ABORT,'Note context mismatch') END;
END;
CREATE TRIGGER jobs_customer_insert AFTER INSERT ON jobs WHEN NEW.customer_id IS NULL BEGIN
 INSERT INTO customers(id,business_id,name,email,site) VALUES(NEW.id,NEW.business_id,NEW.customer,NEW.email,NEW.site);
 UPDATE jobs SET customer_id=NEW.id WHERE id=NEW.id;
END;
CREATE TRIGGER jobs_customer_validate_insert BEFORE INSERT ON jobs WHEN NEW.customer_id IS NOT NULL BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM customers WHERE business_id=NEW.business_id AND id=NEW.customer_id) THEN RAISE(ABORT,'Customer scope mismatch') END;
END;
CREATE TRIGGER jobs_customer_validate_update BEFORE UPDATE OF customer_id,business_id ON jobs BEGIN
 SELECT CASE WHEN NEW.customer_id IS NULL OR NOT EXISTS(SELECT 1 FROM customers WHERE business_id=NEW.business_id AND id=NEW.customer_id) THEN RAISE(ABORT,'Customer scope mismatch') END;
END;
CREATE TRIGGER learning_scope_validate_insert BEFORE INSERT ON learning_scopes WHEN NEW.job_id IS NOT NULL BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM jobs WHERE business_id=NEW.business_id AND id=NEW.job_id AND customer_id=NEW.customer_id) THEN RAISE(ABORT,'Job customer scope mismatch') END;
END;
CREATE TRIGGER learning_scope_validate_update BEFORE UPDATE OF customer_id,job_id ON learning_scopes WHEN NEW.job_id IS NOT NULL BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM jobs WHERE business_id=NEW.business_id AND id=NEW.job_id AND customer_id=NEW.customer_id) THEN RAISE(ABORT,'Job customer scope mismatch') END;
END;
CREATE TRIGGER memory_scope_validate_insert BEFORE INSERT ON memories BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM learning_scopes WHERE business_id=NEW.business_id AND id=NEW.scope_id) THEN RAISE(ABORT,'Memory scope mismatch') END;
END;
CREATE TRIGGER memory_scope_validate_update BEFORE UPDATE OF scope_id,business_id ON memories BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM learning_scopes WHERE business_id=NEW.business_id AND id=NEW.scope_id) THEN RAISE(ABORT,'Memory scope mismatch') END;
END;
ALTER TABLE schema_version RENAME TO schema_version_v1;
CREATE TABLE schema_version(version integer PRIMARY KEY CHECK(version>=1));
INSERT INTO schema_version VALUES(2);
DROP TABLE schema_version_v1;
`;
}

// Version 2 existed before note context columns were introduced. Inspect columns
// so the forward step also accepts the subsequently hardened version-2 schema.
export function learningContextMigration(hasNoteContext: boolean): string {
  return `${
    hasNoteContext
      ? ""
      : `
ALTER TABLE notes ADD COLUMN customer_id text;
ALTER TABLE notes ADD COLUMN context_version integer NOT NULL DEFAULT 1;
UPDATE notes SET customer_id=(SELECT customer_id FROM jobs WHERE jobs.id=notes.job_id AND jobs.business_id=notes.business_id AND jobs.context_version=1);
CREATE TRIGGER IF NOT EXISTS note_context_insert AFTER INSERT ON notes WHEN NEW.customer_id IS NULL BEGIN
 UPDATE notes SET customer_id=(SELECT customer_id FROM jobs WHERE business_id=NEW.business_id AND id=NEW.job_id),context_version=(SELECT context_version FROM jobs WHERE business_id=NEW.business_id AND id=NEW.job_id) WHERE id=NEW.id;
END;
CREATE TRIGGER IF NOT EXISTS note_context_validate_insert BEFORE INSERT ON notes WHEN NEW.customer_id IS NOT NULL BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM jobs WHERE business_id=NEW.business_id AND id=NEW.job_id AND customer_id=NEW.customer_id AND context_version=NEW.context_version) THEN RAISE(ABORT,'Note context mismatch') END;
END;
CREATE TRIGGER IF NOT EXISTS note_context_validate_update BEFORE UPDATE OF job_id,customer_id,context_version,business_id ON notes BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM jobs WHERE business_id=NEW.business_id AND id=NEW.job_id AND customer_id=NEW.customer_id AND context_version=NEW.context_version) THEN RAISE(ABORT,'Note context mismatch') END;
END;
UPDATE memories SET status='review',source='legacy_review',version=version+1 WHERE scope_id='business' AND category='other' AND status='confirmed';
`
  }
UPDATE schema_version SET version=3;
`;
}

export function scheduleMigration(): string {
  return `ALTER TABLE jobs ADD COLUMN scheduled_at text;
ALTER TABLE jobs ADD COLUMN time_zone text NOT NULL DEFAULT 'Europe/Dublin';
UPDATE schema_version SET version=4;`;
}
