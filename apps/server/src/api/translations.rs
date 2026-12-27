use axum::{
    Json,
    extract::{Path, Query, State},
};
use serde::Deserialize;
use uuid::Uuid;

use crate::{
    app::AppState,
    errors::AppResult,
    translation::{ChapterTranslationsResponse, TranslateBatchRequest, TranslateBatchResponse},
};

#[derive(Debug, Deserialize)]
pub struct ChapterTranslationsQuery {
    pub target_language: Option<String>,
    pub prompt_version: Option<String>,
}

pub async fn list_chapter_translations(
    State(state): State<AppState>,
    Path(chapter_id): Path<Uuid>,
    Query(query): Query<ChapterTranslationsQuery>,
) -> AppResult<Json<ChapterTranslationsResponse>> {
    let result = crate::translation::service::get_chapter_translations(
        &state.db,
        chapter_id,
        query.target_language,
        query.prompt_version,
        state.provider.name(),
        state.provider.model(),
    )
    .await?;
    Ok(Json(result))
}

pub async fn translate_batch(
    State(state): State<AppState>,
    Json(req): Json<TranslateBatchRequest>,
) -> AppResult<Json<TranslateBatchResponse>> {
    let result = crate::translation::service::translate_batch(&state, req).await?;
    Ok(Json(result))
}
