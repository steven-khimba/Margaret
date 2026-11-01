-- Publication is an owner-approved pointer, independent of draft numbering.
ALTER TABLE jobs ADD COLUMN IF NOT EXISTS published_quote_id text REFERENCES quotes(id);
-- Backfill existing businesses without relying on a privileged RLS bypass.
DO $$ DECLARE b record; BEGIN
 FOR b IN SELECT id FROM businesses LOOP
  PERFORM set_config('app.business_id',b.id,true);
  UPDATE jobs j SET published_quote_id=(SELECT q.id FROM quotes q WHERE q.job_id=j.id AND q.business_id=j.business_id AND q.status IN ('approved','accepted') ORDER BY q.version DESC LIMIT 1)
   WHERE j.business_id=b.id AND j.status<>'cancelled' AND j.published_quote_id IS NULL;
 END LOOP;
END $$;
CREATE OR REPLACE FUNCTION public_quote(token text) RETURNS TABLE(id text, version integer, lines jsonb, terms text, total bigint, currency text, status text) LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE b text; BEGIN
 SELECT t.business_id INTO b FROM quote_access_tokens t WHERE t.token_hash=token;
 IF b IS NULL THEN RETURN; END IF;
 PERFORM set_config('app.business_id',b,true);
 RETURN QUERY SELECT q.id,q.version,q.lines,q.terms,q.total,q.currency,q.status
 FROM quotes q JOIN jobs j ON j.id=q.job_id AND j.business_id=q.business_id
 WHERE q.token_hash=token AND q.business_id=b AND j.published_quote_id=q.id AND j.status<>'cancelled'
  AND q.expires_at>now() AND q.status IN ('approved','accepted');
END $$;
CREATE OR REPLACE FUNCTION accept_public_quote(token text, signer text) RETURNS TABLE(accepted boolean) LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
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
