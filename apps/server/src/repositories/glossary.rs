use sqlx::PgPool;
use uuid::Uuid;

use crate::{
    errors::{AppError, AppResult},
    glossary::{GlossaryEntry, UpsertGlossaryInput},
};

pub async fn list_glossary(pool: &PgPool, novel_id: Uuid) -> AppResult<Vec<GlossaryEntry>> {
    let exists = sqlx::query_scalar::<_, bool>("SELECT EXISTS(SELECT 1 FROM novels WHERE id = $1)")
        .bind(novel_id)
        .fetch_one(pool)
        .await?;
    if !exists {
        return Err(AppError::NotFound(format!("Novel {novel_id} not found")));
    }

    let entries = sqlx::query_as::<_, GlossaryEntry>(
        r#"
        SELECT id, novel_id, source_term, translated_term, description, category, created_at, updated_at
        FROM glossary_entries
        WHERE novel_id = $1
        ORDER BY source_term ASC
        "#,
    )
    .bind(novel_id)
    .fetch_all(pool)
    .await?;
    Ok(entries)
}

pub async fn upsert_glossary_entry(
    pool: &PgPool,
    novel_id: Uuid,
    input: &UpsertGlossaryInput,
) -> AppResult<GlossaryEntry> {
    let exists = sqlx::query_scalar::<_, bool>("SELECT EXISTS(SELECT 1 FROM novels WHERE id = $1)")
        .bind(novel_id)
        .fetch_one(pool)
        .await?;
    if !exists {
        return Err(AppError::NotFound(format!("Novel {novel_id} not found")));
    }

    let source_term = input.source_term.trim();
    let translated_term = input.translated_term.trim();
    if source_term.is_empty() || translated_term.is_empty() {
        return Err(AppError::Validation(
            "source_term and translated_term are required".to_string(),
        ));
    }

    let entry = sqlx::query_as::<_, GlossaryEntry>(
        r#"
        INSERT INTO glossary_entries (novel_id, source_term, translated_term, description, category)
        VALUES ($1, $2, $3, $4, $5)
        ON CONFLICT (novel_id, source_term)
        DO UPDATE SET translated_term = EXCLUDED.translated_term,
                      description = EXCLUDED.description,
                      category = EXCLUDED.category,
                      updated_at = NOW()
        RETURNING id, novel_id, source_term, translated_term, description, category, created_at, updated_at
        "#,
    )
    .bind(novel_id)
    .bind(source_term)
    .bind(translated_term)
    .bind(input.description.as_ref().map(|s| s.trim().to_string()).filter(|s| !s.is_empty()))
    .bind(input.category.as_ref().map(|s| s.trim().to_string()).filter(|s| !s.is_empty()))
    .fetch_one(pool)
    .await?;

    Ok(entry)
}
