-- Fix 1: allow legitimately repeated paragraph texts within the same chapter.
-- Order is the source of truth for paragraphs; hash is kept for traceability.
ALTER TABLE paragraphs DROP CONSTRAINT IF EXISTS paragraphs_chapter_hash_uq;

-- Fix 2: make translation cache distinguish provider+model to avoid wrong reuse.
ALTER TABLE translations DROP CONSTRAINT IF EXISTS translations_paragraph_lang_prompt_uq;
ALTER TABLE translations
    ADD CONSTRAINT translations_paragraph_lang_prompt_provider_model_uq
    UNIQUE (paragraph_id, target_language, prompt_version, provider, model);

DROP INDEX IF EXISTS idx_translations_lookup;
CREATE INDEX IF NOT EXISTS idx_translations_lookup
    ON translations(paragraph_id, target_language, prompt_version, provider, model);
