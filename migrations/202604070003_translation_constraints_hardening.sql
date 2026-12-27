-- Safety hardening: normalize legacy null/empty provider/model before enforcing NOT NULL.
-- Safe for fresh DBs (no-op) and for existing DBs with legacy rows.
UPDATE translations SET provider = 'unknown' WHERE provider IS NULL OR BTRIM(provider) = '';
UPDATE translations SET model = 'unknown' WHERE model IS NULL OR BTRIM(model) = '';

ALTER TABLE translations ALTER COLUMN provider SET NOT NULL;
ALTER TABLE translations ALTER COLUMN model SET NOT NULL;
ALTER TABLE translations ALTER COLUMN target_language SET NOT NULL;
ALTER TABLE translations ALTER COLUMN prompt_version SET NOT NULL;
ALTER TABLE translations ALTER COLUMN paragraph_id SET NOT NULL;
