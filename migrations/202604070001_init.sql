-- YomiTranslate initial schema
CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TABLE IF NOT EXISTS novels (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    title TEXT NOT NULL,
    source_url TEXT NOT NULL,
    source_language TEXT NOT NULL DEFAULT 'ja',
    target_language TEXT NOT NULL DEFAULT 'es',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT novels_source_url_lang_uq UNIQUE (source_url, target_language),
    CONSTRAINT novels_lang_not_empty CHECK (source_language <> '' AND target_language <> '')
);

CREATE TABLE IF NOT EXISTS chapters (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    novel_id UUID NOT NULL REFERENCES novels(id) ON DELETE CASCADE,
    chapter_number INTEGER,
    title TEXT,
    source_url TEXT NOT NULL,
    content_hash TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chapters_novel_url_uq UNIQUE (novel_id, source_url),
    CONSTRAINT chapters_content_hash_not_empty CHECK (content_hash <> '')
);

CREATE INDEX IF NOT EXISTS idx_chapters_novel_id ON chapters(novel_id);
CREATE INDEX IF NOT EXISTS idx_chapters_novel_number ON chapters(novel_id, chapter_number);

CREATE TABLE IF NOT EXISTS paragraphs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    chapter_id UUID NOT NULL REFERENCES chapters(id) ON DELETE CASCADE,
    ordinal INTEGER NOT NULL,
    source_text TEXT NOT NULL,
    content_hash TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT paragraphs_chapter_ordinal_uq UNIQUE (chapter_id, ordinal),
    CONSTRAINT paragraphs_chapter_hash_uq UNIQUE (chapter_id, content_hash),
    CONSTRAINT paragraphs_ordinal_positive CHECK (ordinal >= 0),
    CONSTRAINT paragraphs_source_text_not_empty CHECK (source_text <> '')
);

CREATE INDEX IF NOT EXISTS idx_paragraphs_chapter_id ON paragraphs(chapter_id);
CREATE INDEX IF NOT EXISTS idx_paragraphs_hash ON paragraphs(content_hash);

CREATE TABLE IF NOT EXISTS translations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    paragraph_id UUID NOT NULL REFERENCES paragraphs(id) ON DELETE CASCADE,
    target_language TEXT NOT NULL DEFAULT 'es',
    translated_text TEXT NOT NULL,
    provider TEXT NOT NULL,
    model TEXT NOT NULL,
    prompt_version TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT translations_paragraph_lang_prompt_uq UNIQUE (paragraph_id, target_language, prompt_version),
    CONSTRAINT translations_text_not_empty CHECK (translated_text <> '')
);

CREATE INDEX IF NOT EXISTS idx_translations_paragraph_id ON translations(paragraph_id);
CREATE INDEX IF NOT EXISTS idx_translations_lookup ON translations(paragraph_id, target_language, prompt_version);

CREATE TABLE IF NOT EXISTS glossary_entries (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    novel_id UUID NOT NULL REFERENCES novels(id) ON DELETE CASCADE,
    source_term TEXT NOT NULL,
    translated_term TEXT NOT NULL,
    description TEXT,
    category TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT glossary_novel_source_uq UNIQUE (novel_id, source_term),
    CONSTRAINT glossary_source_not_empty CHECK (source_term <> ''),
    CONSTRAINT glossary_translated_not_empty CHECK (translated_term <> '')
);

CREATE INDEX IF NOT EXISTS idx_glossary_novel_id ON glossary_entries(novel_id);

-- updated_at trigger helper
CREATE OR REPLACE FUNCTION set_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_novels_updated_at ON novels;
CREATE TRIGGER trg_novels_updated_at
BEFORE UPDATE ON novels
FOR EACH ROW EXECUTE FUNCTION set_updated_at();

DROP TRIGGER IF EXISTS trg_chapters_updated_at ON chapters;
CREATE TRIGGER trg_chapters_updated_at
BEFORE UPDATE ON chapters
FOR EACH ROW EXECUTE FUNCTION set_updated_at();

DROP TRIGGER IF EXISTS trg_translations_updated_at ON translations;
CREATE TRIGGER trg_translations_updated_at
BEFORE UPDATE ON translations
FOR EACH ROW EXECUTE FUNCTION set_updated_at();

DROP TRIGGER IF EXISTS trg_glossary_updated_at ON glossary_entries;
CREATE TRIGGER trg_glossary_updated_at
BEFORE UPDATE ON glossary_entries
FOR EACH ROW EXECUTE FUNCTION set_updated_at();
