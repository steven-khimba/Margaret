-- Run after schema initialization as the database/schema/role administrator.
-- These are NOLOGIN groups. Grant margaret_runtime to a dedicated API login.
DO $$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='margaret_runtime') THEN
  CREATE ROLE margaret_runtime NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='margaret_quote_owner') THEN
  CREATE ROLE margaret_quote_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
 END IF;
 IF EXISTS(SELECT 1 FROM pg_roles WHERE rolname IN ('margaret_runtime','margaret_quote_owner') AND (rolsuper OR rolbypassrls OR rolcanlogin)) THEN
  RAISE EXCEPTION 'Margaret group roles must be NOLOGIN NOSUPERUSER NOBYPASSRLS';
 END IF;
END $$;
GRANT USAGE ON SCHEMA public TO margaret_runtime,margaret_quote_owner;
GRANT SELECT,INSERT ON businesses,memberships TO margaret_runtime;
-- SELECT ... FOR UPDATE needs UPDATE privilege on at least one selected column.
GRANT UPDATE(id) ON businesses TO margaret_runtime;
GRANT SELECT,INSERT,UPDATE,DELETE ON jobs,notes,quotes,actions,outbox,audit,memories,connections,usage_ledger,subscriptions,assistant_tasks TO margaret_runtime;
GRANT SELECT,INSERT,DELETE ON oauth_pending TO margaret_runtime;
GRANT UPDATE(browser_started) ON oauth_pending TO margaret_runtime;
GRANT INSERT ON quote_access_tokens TO margaret_runtime;
GRANT SELECT ON quote_access_tokens,quotes,jobs TO margaret_quote_owner;
GRANT UPDATE ON quotes,jobs TO margaret_quote_owner;
GRANT INSERT ON audit TO margaret_quote_owner;
GRANT CREATE ON SCHEMA public TO margaret_quote_owner;
ALTER FUNCTION public_quote(text) OWNER TO margaret_quote_owner;
ALTER FUNCTION accept_public_quote(text,text) OWNER TO margaret_quote_owner;
REVOKE CREATE ON SCHEMA public FROM margaret_quote_owner;
REVOKE ALL ON FUNCTION public_quote(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION accept_public_quote(text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public_quote(text),accept_public_quote(text,text) TO margaret_runtime;

GRANT SELECT,INSERT,UPDATE,DELETE ON customers,learning_scopes,learning_settings,conversations,conversation_items,learning_sources,learning_jobs,learning_evidence,learning_usage,memory_suppressions,generated_drafts TO margaret_runtime;
GRANT SELECT,INSERT ON note_files,note_file_chunks TO margaret_runtime;
