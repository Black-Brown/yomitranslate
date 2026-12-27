use axum::{Json, extract::State};
use serde::Serialize;

use crate::app::AppState;

#[derive(Serialize)]
pub struct HealthResponse {
    pub status: &'static str,
    pub service: &'static str,
    pub version: &'static str,
}

pub async fn health() -> Json<HealthResponse> {
    Json(HealthResponse {
        status: "ok",
        service: "yomitranslate-server",
        version: env!("CARGO_PKG_VERSION"),
    })
}

pub async fn provider_status(
    State(state): State<AppState>,
) -> Json<crate::providers::ProviderStatus> {
    Json(state.provider.status().await)
}
