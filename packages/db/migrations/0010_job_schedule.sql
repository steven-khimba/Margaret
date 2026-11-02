ALTER TABLE jobs ADD COLUMN scheduled_at text;
ALTER TABLE jobs ADD COLUMN time_zone text NOT NULL DEFAULT 'Europe/Dublin';
