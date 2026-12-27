use sqlx::PgPool;
use uuid::Uuid;

use crate::{
    errors::{AppError, AppResult},
    novels::{CreateNovelInput, Novel},
};

pub async fn list_novels(pool: &PgPool) -> AppResult<Vec<Novel>> {
    let novels = sqlx::query_as::<_, Novel>(
        r#"
        SELECT id, title, source_url, source_language, target_language, created_at, updated_at
        FROM novels
        ORDER BY updated_at DESC
        "#,
    )
    .fetch_all(pool)
    .await?;
    Ok(novels)
}

pub async fn get_novel(pool: &PgPool, id: Uuid) -> AppResult<Novel> {
    let novel = sqlx::query_as::<_, Novel>(
        r#"
        SELECT id, title, source_url, source_language, target_language, created_at, updated_at
        FROM novels
        WHERE id = $1
        "#,
    )
    .bind(id)
    .fetch_optional(pool)
    .await?
    .ok_or_else(|| AppError::NotFound(format!("Novel {id} not found")))?;
    Ok(novel)
}

pub async fn create_novel(pool: &PgPool, input: &CreateNovelInput) -> AppResult<Novel> {
    let source_language = input
        .source_language
        .clone()
        .unwrap_or_else(|| "ja".to_string());
    let target_language = input
        .target_language
        .clone()
        .unwrap_or_else(|| "es".to_string());

    let novel = sqlx::query_as::<_, Novel>(
        r#"
        INSERT INTO novels (title, source_url, source_language, target_language)
        VALUES ($1, $2, $3, $4)
        ON CONFLICT (source_url, target_language)
        DO UPDATE SET title = EXCLUDED.title,
                      source_language = EXCLUDED.source_language,
                      updated_at = NOW()
        RETURNING id, title, source_url, source_language, target_language, created_at, updated_at
        "#,
    )
    .bind(&input.title)
    .bind(&input.source_url)
    .bind(&source_language)
    .bind(&target_language)
    .fetch_one(pool)
    .await?;

    Ok(novel)
}
