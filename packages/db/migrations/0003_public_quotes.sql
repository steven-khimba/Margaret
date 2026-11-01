CREATE TABLE IF NOT EXISTS quote_access_tokens (token_hash text PRIMARY KEY, business_id text NOT NULL REFERENCES businesses(id), quote_id text NOT NULL REFERENCES quotes(id));
REVOKE ALL ON quote_access_tokens FROM PUBLIC;
CREATE OR REPLACE FUNCTION public_quote(token text) RETURNS TABLE(id text, version integer, lines jsonb, terms text, total bigint, currency text, status text) LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE b text; BEGIN
 SELECT t.business_id INTO b FROM quote_access_tokens t WHERE t.token_hash=token;
 IF b IS NULL THEN RETURN; END IF;
 PERFORM set_config('app.business_id',b,true);
 RETURN QUERY SELECT q.id,q.version,q.lines,q.terms,q.total,q.currency,q.status FROM quotes q WHERE q.token_hash=token AND q.business_id=b AND q.expires_at>now() AND q.status IN ('approved','accepted') AND q.version=(SELECT max(v.version) FROM quotes v WHERE v.job_id=q.job_id AND v.business_id=b);
END $$;
CREATE OR REPLACE FUNCTION accept_public_quote(token text, signer text) RETURNS TABLE(accepted boolean) LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE q quotes%ROWTYPE; b text; BEGIN
 SELECT t.business_id INTO b FROM quote_access_tokens t WHERE t.token_hash=token;
 IF b IS NULL THEN RETURN QUERY SELECT false; RETURN; END IF;
 PERFORM set_config('app.business_id',b,true);
 SELECT * INTO q FROM quotes WHERE token_hash=token AND business_id=b FOR UPDATE;
 IF q.id IS NULL OR q.expires_at<=now() OR q.status NOT IN ('approved','accepted') OR q.version<>(SELECT max(version) FROM quotes WHERE job_id=q.job_id AND business_id=q.business_id) THEN RETURN QUERY SELECT false; RETURN; END IF;
 IF q.status='accepted' THEN RETURN QUERY SELECT true; RETURN; END IF;
 UPDATE quotes SET status='accepted',accepted_name=signer,accepted_at=now() WHERE quotes.id=q.id;
 UPDATE jobs SET status='accepted',version=jobs.version+1 WHERE jobs.id=q.job_id AND jobs.business_id=q.business_id AND jobs.status='quoted';
 INSERT INTO audit(id,business_id,actor_id,kind,entity_id) VALUES(gen_random_uuid()::text,q.business_id,'quote_recipient','quote.accepted',q.id);
 RETURN QUERY SELECT true;
END $$;
REVOKE ALL ON FUNCTION public_quote(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION accept_public_quote(text,text) FROM PUBLIC;
-- Grant EXECUTE only to the API role. Functions must be owned by a dedicated NOLOGIN
-- role with access to quote_access_tokens and the required quotes/jobs/audit operations.
-- RLS remains enabled: token lookup establishes the business context inside each function.
