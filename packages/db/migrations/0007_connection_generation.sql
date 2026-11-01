-- Consent identity is stable across credential refreshes and replaced on reconnect.
ALTER TABLE connections ADD COLUMN IF NOT EXISTS generation text NOT NULL DEFAULT gen_random_uuid()::text;
