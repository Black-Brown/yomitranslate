use std::{sync::Arc, time::Duration};

use axum::{
    Router,
    extract::DefaultBodyLimit,
    http::{HeaderValue, Method, header},
    middleware,
    routing::{get, post},
};
use sqlx::postgres::PgPoolOptions;
use tower_http::{cors::CorsLayer, timeout::TimeoutLayer, trace::TraceLayer};

use crate::{
    api,
    config::AppConfig,
    errors::AppResult,
    providers::{DeepSeekProvider, OllamaProvider, TranslationProvider},
};

#[derive(Clone)]
pub struct AppState {
    pub db: sqlx::PgPool,
    pub config: Arc<AppConfig>,
    pub provider: Arc<dyn TranslationProvider>,
}

pub async fn build_app(config: AppConfig) -> AppResult<Router> {
    let pool = PgPoolOptions::new()
        .max_connections(10)
        .acquire_timeout(Duration::from_secs(5))
        .connect(&config.database_url)
        .await?;

    // Run migrations from the workspace migrations directory.
    sqlx::migrate!("../../migrations").run(&pool).await?;

    let config = Arc::new(config);
    let provider = build_provider(&config)?;

    let state = AppState {
        db: pool,
        config: config.clone(),
        provider,
    };

    let cors = build_cors(&config);

    let protected_routes = Router::new()
        .route(
            "/novels",
            get(api::novels::list_novels).post(api::novels::create_novel),
        )
        .route("/novels/{id}", get(api::novels::get_novel))
        .route(
            "/novels/{id}/chapters",
            get(api::chapters::list_chapters).post(api::chapters::create_chapter),
        )
        .route(
            "/novels/{id}/glossary",
            get(api::glossary::list_glossary).post(api::glossary::upsert_glossary_entry),
        )
        .route("/chapters/{id}", get(api::chapters::get_chapter))
        .route(
            "/chapters/{id}/translations",
            get(api::translations::list_chapter_translations),
        )
        .route("/translations", post(api::translations::translate_batch))
        .route("/providers/status", get(api::health::provider_status))
        .route_layer(middleware::from_fn_with_state(
            state.clone(),
            api::health::require_api_token,
        ));

    let public_routes = Router::new().route("/health", get(api::health::health));

    let api_routes = public_routes.merge(protected_routes);

    let app = Router::new()
        .nest("/api/v1", api_routes)
        .layer(DefaultBodyLimit::max(
            config.translation_max_request_body_bytes,
        ))
        .layer(TimeoutLayer::with_status_code(
            axum::http::StatusCode::REQUEST_TIMEOUT,
            Duration::from_secs(config.translation_timeout_secs.max(30)),
        ))
        .layer(TraceLayer::new_for_http())
        .layer(cors)
        .with_state(state);

    Ok(app)
}

fn build_provider(config: &AppConfig) -> AppResult<Arc<dyn TranslationProvider>> {
    match config.translation_provider.as_str() {
        "ollama" => Ok(Arc::new(OllamaProvider::new(
            config.ollama_base_url.clone(),
            config.ollama_model.clone(),
            config.translation_timeout_secs,
        ))),
        // "deepseek" also works for OpenAI-compatible gateways (e.g. Token Harbor)
        // by setting DEEPSEEK_BASE_URL + DEEPSEEK_API_KEY + DEEPSEEK_MODEL.
        "deepseek" => {
            let key = config.deepseek_api_key.clone().ok_or_else(|| {
                crate::errors::AppError::Validation(
                    "DEEPSEEK_API_KEY is required when TRANSLATION_PROVIDER=deepseek".to_string(),
                )
            })?;
            Ok(Arc::new(DeepSeekProvider::new(
                config.deepseek_base_url.clone(),
                key,
                config.deepseek_model.clone(),
                config.translation_timeout_secs,
            )))
        }
        "mock" => Ok(Arc::new(crate::providers::MockProvider::new())),
        other => Err(crate::errors::AppError::Validation(format!(
            "Unsupported provider: {other}"
        ))),
    }
}

fn build_cors(config: &AppConfig) -> CorsLayer {
    let origins: Vec<HeaderValue> = config
        .cors_allowed_origins
        .iter()
        .filter_map(|o| o.parse::<HeaderValue>().ok())
        .collect();

    // If no valid origins configured, fall back to localhost only.
    let cors = if origins.is_empty() {
        CorsLayer::new().allow_origin([
            HeaderValue::from_static("http://localhost:3000"),
            HeaderValue::from_static("http://127.0.0.1:3000"),
        ])
    } else {
        CorsLayer::new().allow_origin(origins)
    };

    cors.allow_methods([Method::GET, Method::POST, Method::OPTIONS])
        .allow_headers([header::CONTENT_TYPE, header::ACCEPT, header::AUTHORIZATION])
        .max_age(Duration::from_secs(600))
}
