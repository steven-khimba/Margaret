-- Forward upgrade for databases that applied the original learning migration.
DO $$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='notes' AND column_name='customer_id') THEN
  ALTER TABLE notes ADD COLUMN customer_id text;
  ALTER TABLE notes ADD COLUMN context_version integer NOT NULL DEFAULT 1;
  UPDATE notes SET customer_id=(SELECT customer_id FROM jobs WHERE jobs.id=notes.job_id AND jobs.business_id=notes.business_id AND jobs.context_version=1);
  UPDATE memories SET status='review',source='legacy_review',version=version+1 WHERE scope_id='business' AND category='other' AND status='confirmed';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conname='notes_customer_fk' AND conrelid='notes'::regclass) THEN
  ALTER TABLE notes ADD CONSTRAINT notes_customer_fk FOREIGN KEY(business_id,customer_id) REFERENCES customers(business_id,id);
 END IF;
END $$;

CREATE OR REPLACE FUNCTION ensure_note_context() RETURNS trigger LANGUAGE plpgsql AS $$ DECLARE current_customer text; current_version integer; BEGIN
 SELECT customer_id,context_version INTO current_customer,current_version FROM jobs WHERE business_id=NEW.business_id AND id=NEW.job_id;
 IF NEW.customer_id IS NULL THEN NEW.customer_id=current_customer; NEW.context_version=current_version; END IF;
 IF NEW.customer_id IS DISTINCT FROM current_customer OR NEW.context_version IS DISTINCT FROM current_version THEN RAISE EXCEPTION 'Note context mismatch'; END IF;
 RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS note_context_insert ON notes;
CREATE TRIGGER note_context_insert BEFORE INSERT ON notes FOR EACH ROW EXECUTE FUNCTION ensure_note_context();

DROP TRIGGER IF EXISTS note_context_update ON notes;
CREATE TRIGGER note_context_update BEFORE UPDATE OF job_id,customer_id,context_version,business_id ON notes FOR EACH ROW EXECUTE FUNCTION ensure_note_context();
