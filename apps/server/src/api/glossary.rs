use axum::{
    Json,
    extract::{Path, State},
    http::StatusCode,
};
use uuid::Uuid;

use crate::{
    app::AppState,
    errors::AppResult,
    glossary::{GlossaryEntryResponse, UpsertGlossaryInput},
    repositories,
};

pub async fn list_glossary(
    State(state): State<AppState>,
    Path(novel_id): Path<Uuid>,
) -> AppResult<Json<Vec<GlossaryEntryResponse>>> {
    let entries = repositories::glossary::list_glossary(&state.db, novel_id).await?;
    Ok(Json(entries.into_iter().map(Into::into).collect()))
}

pub async fn upsert_glossary_entry(
    State(state): State<AppState>,
    Path(novel_id): Path<Uuid>,
    Json(input): Json<UpsertGlossaryInput>,
) -> AppResult<(StatusCode, Json<GlossaryEntryResponse>)> {
    let entry = repositories::glossary::upsert_glossary_entry(&state.db, novel_id, &input).await?;
    Ok((StatusCode::OK, Json(entry.into())))
}
