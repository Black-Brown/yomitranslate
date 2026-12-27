use axum::{
    Json,
    extract::{Path, State},
    http::StatusCode,
};
use uuid::Uuid;

use crate::{
    app::AppState,
    errors::{AppError, AppResult},
    novels::{CreateNovelInput, NovelResponse},
    repositories,
};

pub async fn list_novels(State(state): State<AppState>) -> AppResult<Json<Vec<NovelResponse>>> {
    let novels = repositories::novels::list_novels(&state.db).await?;
    Ok(Json(novels.into_iter().map(Into::into).collect()))
}

pub async fn get_novel(
    State(state): State<AppState>,
    Path(id): Path<Uuid>,
) -> AppResult<Json<NovelResponse>> {
    let novel = repositories::novels::get_novel(&state.db, id).await?;
    Ok(Json(novel.into()))
}

pub async fn create_novel(
    State(state): State<AppState>,
    Json(input): Json<CreateNovelInput>,
) -> AppResult<(StatusCode, Json<NovelResponse>)> {
    validate_novel_input(&input)?;
    let novel = repositories::novels::create_novel(&state.db, &input).await?;
    Ok((StatusCode::CREATED, Json(novel.into())))
}

fn validate_novel_input(input: &CreateNovelInput) -> AppResult<()> {
    if input.title.trim().is_empty() {
        return Err(AppError::Validation("title is required".into()));
    }
    if input.title.chars().count() > 500 {
        return Err(AppError::Validation(
            "title is too long (max 500 chars)".into(),
        ));
    }
    if input.source_url.trim().is_empty() {
        return Err(AppError::Validation("source_url is required".into()));
    }
    if input.source_url.chars().count() > 2000 {
        return Err(AppError::Validation(
            "source_url is too long (max 2000 chars)".into(),
        ));
    }
    if let Some(lang) = &input.source_language
        && (lang.trim().is_empty() || lang.len() > 16)
    {
        return Err(AppError::Validation("source_language is invalid".into()));
    }
    if let Some(lang) = &input.target_language
        && (lang.trim().is_empty() || lang.len() > 16)
    {
        return Err(AppError::Validation("target_language is invalid".into()));
    }
    Ok(())
}
