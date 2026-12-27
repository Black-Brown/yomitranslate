use sqlx::PgPool;
use uuid::Uuid;

use crate::{errors::AppResult, translation::TranslationRecord};

#[derive(Debug, Clone, sqlx::FromRow)]
pub struct ParagraphWithTranslationRow {
    pub paragraph_id: Uuid,
    pub chapter_id: Uuid,
    pub ordinal: i32,
    pub source_text: String,
    pub source_hash: String,
    pub translation_id: Option<Uuid>,
    pub translated_text: Option<String>,
    pub provider: Option<String>,
    pub model: Option<String>,
    pub prompt_version: Option<String>,
}

pub async fn get_paragraphs_with_translations(
    pool: &PgPool,
    chapter_id: Uuid,
    target_language: &str,
    prompt_version: &str,
    provider: &str,
    model: &str,
) -> AppResult<Vec<ParagraphWithTranslationRow>> {
    let rows = sqlx::query_as::<_, ParagraphWithTranslationRow>(
        r#"
        SELECT
            p.id AS paragraph_id,
            p.chapter_id,
            p.ordinal,
            p.source_text,
            p.content_hash AS source_hash,
            t.id AS translation_id,
            t.translated_text,
            t.provider,
            t.model,
            t.prompt_version
        FROM paragraphs p
        LEFT JOIN translations t
          ON t.paragraph_id = p.id
         AND t.target_language = $2
         AND t.prompt_version = $3
         AND t.provider = $4
         AND t.model = $5
        WHERE p.chapter_id = $1
        ORDER BY p.ordinal ASC
        "#,
    )
    .bind(chapter_id)
    .bind(target_language)
    .bind(prompt_version)
    .bind(provider)
    .bind(model)
    .fetch_all(pool)
    .await?;
    Ok(rows)
}

pub async fn upsert_translation(
    pool: &PgPool,
    paragraph_id: Uuid,
    target_language: &str,
    translated_text: &str,
    provider: &str,
    model: &str,
    prompt_version: &str,
) -> AppResult<TranslationRecord> {
    let rec = sqlx::query_as::<_, TranslationRecord>(
        r#"
        INSERT INTO translations (paragraph_id, target_language, translated_text, provider, model, prompt_version)
        VALUES ($1, $2, $3, $4, $5, $6)
        ON CONFLICT (paragraph_id, target_language, prompt_version, provider, model)
        DO UPDATE SET translated_text = EXCLUDED.translated_text,
                      updated_at = NOW()
        RETURNING id, paragraph_id, target_language, translated_text, provider, model, prompt_version, created_at, updated_at
        "#,
    )
    .bind(paragraph_id)
    .bind(target_language)
    .bind(translated_text)
    .bind(provider)
    .bind(model)
    .bind(prompt_version)
    .fetch_one(pool)
    .await?;
    Ok(rec)
}

pub async fn find_translation(
    pool: &PgPool,
    paragraph_id: Uuid,
    target_language: &str,
    prompt_version: &str,
    provider: &str,
    model: &str,
) -> AppResult<Option<TranslationRecord>> {
    let rec = sqlx::query_as::<_, TranslationRecord>(
        r#"
        SELECT id, paragraph_id, target_language, translated_text, provider, model, prompt_version, created_at, updated_at
        FROM translations
        WHERE paragraph_id = $1 AND target_language = $2 AND prompt_version = $3
          AND provider = $4 AND model = $5
        "#,
    )
    .bind(paragraph_id)
    .bind(target_language)
    .bind(prompt_version)
    .bind(provider)
    .bind(model)
    .fetch_optional(pool)
    .await?;
    Ok(rec)
}
