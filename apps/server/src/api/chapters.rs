use axum::{
    Json,
    extract::{Path, State},
    http::StatusCode,
};
use uuid::Uuid;

use crate::{
    app::AppState,
    chapters::{ChapterResponse, ChapterSummaryResponse, CreateChapterInput},
    errors::{AppError, AppResult},
    repositories,
};

pub async fn list_chapters(
    State(state): State<AppState>,
    Path(novel_id): Path<Uuid>,
) -> AppResult<Json<Vec<ChapterSummaryResponse>>> {
    let chapters = repositories::chapters::list_chapters(&state.db, novel_id).await?;
    Ok(Json(chapters.into_iter().map(Into::into).collect()))
}

pub async fn get_chapter(
    State(state): State<AppState>,
    Path(chapter_id): Path<Uuid>,
) -> AppResult<Json<ChapterResponse>> {
    let chapter = repositories::chapters::get_chapter(&state.db, chapter_id).await?;
    let paragraph_count =
        repositories::chapters::get_chapter_paragraph_count(&state.db, chapter_id).await?;
    Ok(Json(ChapterResponse {
        id: chapter.id,
        novel_id: chapter.novel_id,
        chapter_number: chapter.chapter_number,
        title: chapter.title,
        source_url: chapter.source_url,
        content_hash: chapter.content_hash,
        created_at: chapter.created_at,
        updated_at: chapter.updated_at,
        paragraph_count,
    }))
}

pub async fn create_chapter(
    State(state): State<AppState>,
    Path(novel_id): Path<Uuid>,
    Json(input): Json<CreateChapterInput>,
) -> AppResult<(StatusCode, Json<serde_json::Value>)> {
    validate_chapter_input(&input)?;
    let (chapter, paragraph_count, was_created, content_changed) =
        repositories::chapters::upsert_chapter_with_paragraphs(&state.db, novel_id, &input).await?;

    let status = if was_created {
        StatusCode::CREATED
    } else {
        StatusCode::OK
    };

    Ok((
        status,
        Json(serde_json::json!({
            "chapter": ChapterResponse {
                id: chapter.id,
                novel_id: chapter.novel_id,
                chapter_number: chapter.chapter_number,
                title: chapter.title,
                source_url: chapter.source_url,
                content_hash: chapter.content_hash,
                created_at: chapter.created_at,
                updated_at: chapter.updated_at,
                paragraph_count,
            },
            "was_created": was_created,
            "content_changed": content_changed
        })),
    ))
}

fn validate_chapter_input(input: &CreateChapterInput) -> AppResult<()> {
    if input.source_url.trim().is_empty() {
        return Err(AppError::Validation("source_url is required".into()));
    }
    if input.source_url.chars().count() > 2000 {
        return Err(AppError::Validation(
            "source_url is too long (max 2000 chars)".into(),
        ));
    }
    if let Some(title) = &input.title
        && title.chars().count() > 500
    {
        return Err(AppError::Validation(
            "title is too long (max 500 chars)".into(),
        ));
    }
    if input.paragraphs.is_empty() {
        return Err(AppError::Validation("paragraphs must not be empty".into()));
    }
    Ok(())
}
