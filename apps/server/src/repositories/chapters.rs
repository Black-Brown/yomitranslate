use sqlx::PgPool;
use uuid::Uuid;

use crate::{
    chapters::{Chapter, ChapterParagraphInput, CreateChapterInput},
    errors::{AppError, AppResult},
    paragraphs::Paragraph,
    repositories::{chapter_content_hash, sha256_hex},
};

pub async fn list_chapters(pool: &PgPool, novel_id: Uuid) -> AppResult<Vec<Chapter>> {
    // Ensure novel exists
    let exists = sqlx::query_scalar::<_, bool>("SELECT EXISTS(SELECT 1 FROM novels WHERE id = $1)")
        .bind(novel_id)
        .fetch_one(pool)
        .await?;
    if !exists {
        return Err(AppError::NotFound(format!("Novel {novel_id} not found")));
    }

    let chapters = sqlx::query_as::<_, Chapter>(
        r#"
        SELECT id, novel_id, chapter_number, title, source_url, content_hash, created_at, updated_at
        FROM chapters
        WHERE novel_id = $1
        ORDER BY chapter_number ASC NULLS LAST, created_at ASC
        "#,
    )
    .bind(novel_id)
    .fetch_all(pool)
    .await?;
    Ok(chapters)
}

pub async fn get_chapter(pool: &PgPool, chapter_id: Uuid) -> AppResult<Chapter> {
    let chapter = sqlx::query_as::<_, Chapter>(
        r#"
        SELECT id, novel_id, chapter_number, title, source_url, content_hash, created_at, updated_at
        FROM chapters
        WHERE id = $1
        "#,
    )
    .bind(chapter_id)
    .fetch_optional(pool)
    .await?
    .ok_or_else(|| AppError::NotFound(format!("Chapter {chapter_id} not found")))?;
    Ok(chapter)
}

pub async fn get_chapter_paragraph_count(pool: &PgPool, chapter_id: Uuid) -> AppResult<i64> {
    let count =
        sqlx::query_scalar::<_, i64>("SELECT COUNT(*) FROM paragraphs WHERE chapter_id = $1")
            .bind(chapter_id)
            .fetch_one(pool)
            .await?;
    Ok(count)
}

pub async fn get_paragraphs_for_chapter(
    pool: &PgPool,
    chapter_id: Uuid,
) -> AppResult<Vec<Paragraph>> {
    let paragraphs = sqlx::query_as::<_, Paragraph>(
        r#"
        SELECT id, chapter_id, ordinal, source_text, content_hash, created_at
        FROM paragraphs
        WHERE chapter_id = $1
        ORDER BY ordinal ASC
        "#,
    )
    .bind(chapter_id)
    .fetch_all(pool)
    .await?;
    Ok(paragraphs)
}

/// Creates or updates a chapter and its paragraphs.
/// If the chapter (novel_id, source_url) exists and content hash changed, paragraphs are replaced.
/// Returns (chapter, paragraph_count, was_created, content_changed).
pub async fn upsert_chapter_with_paragraphs(
    pool: &PgPool,
    novel_id: Uuid,
    input: &CreateChapterInput,
) -> AppResult<(Chapter, i64, bool, bool)> {
    // Ensure novel exists
    let exists = sqlx::query_scalar::<_, bool>("SELECT EXISTS(SELECT 1 FROM novels WHERE id = $1)")
        .bind(novel_id)
        .fetch_one(pool)
        .await?;
    if !exists {
        return Err(AppError::NotFound(format!("Novel {novel_id} not found")));
    }

    validate_paragraphs(&input.paragraphs)?;

    let normalized: Vec<(i32, String)> = input
        .paragraphs
        .iter()
        .map(|p| (p.ordinal, p.source_text.trim().to_string()))
        .collect();
    let content_hash = chapter_content_hash(&normalized);

    let mut tx = pool.begin().await?;

    let existing = sqlx::query_as::<_, Chapter>(
        r#"
        SELECT id, novel_id, chapter_number, title, source_url, content_hash, created_at, updated_at
        FROM chapters
        WHERE novel_id = $1 AND source_url = $2
        "#,
    )
    .bind(novel_id)
    .bind(&input.source_url)
    .fetch_optional(&mut *tx)
    .await?;

    let (chapter, was_created, content_changed) = if let Some(existing) = existing {
        let content_changed = existing.content_hash != content_hash;
        let updated = sqlx::query_as::<_, Chapter>(
            r#"
            UPDATE chapters
            SET chapter_number = $2,
                title = $3,
                content_hash = $4,
                updated_at = NOW()
            WHERE id = $1
            RETURNING id, novel_id, chapter_number, title, source_url, content_hash, created_at, updated_at
            "#,
        )
        .bind(existing.id)
        .bind(input.chapter_number)
        .bind(&input.title)
        .bind(&content_hash)
        .fetch_one(&mut *tx)
        .await?;

        if content_changed {
            // Replace paragraphs. Old translations are cascade-deleted via FK on paragraphs.
            sqlx::query("DELETE FROM paragraphs WHERE chapter_id = $1")
                .bind(updated.id)
                .execute(&mut *tx)
                .await?;
            insert_paragraphs(&mut tx, updated.id, &normalized).await?;
        } else {
            // Ensure paragraphs exist (idempotent) - if none, insert.
            let count = sqlx::query_scalar::<_, i64>(
                "SELECT COUNT(*) FROM paragraphs WHERE chapter_id = $1",
            )
            .bind(updated.id)
            .fetch_one(&mut *tx)
            .await?;
            if count == 0 {
                insert_paragraphs(&mut tx, updated.id, &normalized).await?;
            }
        }

        (updated, false, content_changed)
    } else {
        let created = sqlx::query_as::<_, Chapter>(
            r#"
            INSERT INTO chapters (novel_id, chapter_number, title, source_url, content_hash)
            VALUES ($1, $2, $3, $4, $5)
            RETURNING id, novel_id, chapter_number, title, source_url, content_hash, created_at, updated_at
            "#,
        )
        .bind(novel_id)
        .bind(input.chapter_number)
        .bind(&input.title)
        .bind(&input.source_url)
        .bind(&content_hash)
        .fetch_one(&mut *tx)
        .await?;

        insert_paragraphs(&mut tx, created.id, &normalized).await?;
        (created, true, true)
    };

    let paragraph_count =
        sqlx::query_scalar::<_, i64>("SELECT COUNT(*) FROM paragraphs WHERE chapter_id = $1")
            .bind(chapter.id)
            .fetch_one(&mut *tx)
            .await?;

    tx.commit().await?;
    Ok((chapter, paragraph_count, was_created, content_changed))
}

async fn insert_paragraphs(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    chapter_id: Uuid,
    paragraphs: &[(i32, String)],
) -> AppResult<()> {
    for (ordinal, text) in paragraphs {
        let hash = sha256_hex(text);
        // Order (ordinal) is the identity of a paragraph within a chapter.
        // Repeated source_text is allowed (e.g. separators/short refrains), so we do NOT
        // enforce uniqueness by content hash.
        sqlx::query(
            r#"
            INSERT INTO paragraphs (chapter_id, ordinal, source_text, content_hash)
            VALUES ($1, $2, $3, $4)
            ON CONFLICT (chapter_id, ordinal) DO UPDATE
            SET source_text = EXCLUDED.source_text,
                content_hash = EXCLUDED.content_hash
            "#,
        )
        .bind(chapter_id)
        .bind(ordinal)
        .bind(text)
        .bind(hash)
        .execute(&mut **tx)
        .await?;
    }
    Ok(())
}

fn validate_paragraphs(paragraphs: &[ChapterParagraphInput]) -> AppResult<()> {
    if paragraphs.is_empty() {
        return Err(AppError::Validation(
            "Chapter must contain at least one paragraph".to_string(),
        ));
    }
    if paragraphs.len() > 5000 {
        return Err(AppError::Validation(
            "Too many paragraphs in a single chapter (max 5000)".to_string(),
        ));
    }
    let mut seen = std::collections::HashSet::new();
    for p in paragraphs {
        if p.ordinal < 0 {
            return Err(AppError::Validation(format!(
                "Paragraph ordinal must be >= 0 (got {})",
                p.ordinal
            )));
        }
        if p.source_text.trim().is_empty() {
            return Err(AppError::Validation(format!(
                "Paragraph {} has empty source_text",
                p.ordinal
            )));
        }
        if p.source_text.chars().count() > 20_000 {
            return Err(AppError::Validation(format!(
                "Paragraph {} exceeds max length (20000 chars)",
                p.ordinal
            )));
        }
        if !seen.insert(p.ordinal) {
            return Err(AppError::Validation(format!(
                "Duplicate paragraph ordinal: {}",
                p.ordinal
            )));
        }
    }
    Ok(())
}
