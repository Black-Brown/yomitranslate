pub mod service;

use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

#[derive(Debug, Clone, Serialize, Deserialize, sqlx::FromRow)]
pub struct TranslationRecord {
    pub id: Uuid,
    pub paragraph_id: Uuid,
    pub target_language: String,
    pub translated_text: String,
    pub provider: String,
    pub model: String,
    pub prompt_version: String,
    pub created_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
}

#[derive(Debug, Clone, Serialize)]
pub struct TranslationItemResponse {
    pub paragraph_id: Uuid,
    pub ordinal: i32,
    pub source_text: String,
    pub source_hash: String,
    pub translated_text: Option<String>,
    pub provider: Option<String>,
    pub model: Option<String>,
    pub prompt_version: Option<String>,
    pub cached: bool,
}

#[derive(Debug, Clone, Serialize)]
pub struct ChapterTranslationsResponse {
    pub chapter_id: Uuid,
    pub novel_id: Uuid,
    pub target_language: String,
    pub prompt_version: String,
    pub total_paragraphs: usize,
    pub translated_paragraphs: usize,
    pub items: Vec<TranslationItemResponse>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct TranslateBatchRequest {
    pub chapter_id: Uuid,
    /// Optional: translate only these paragraph IDs. If omitted, translates missing paragraphs in chapter.
    pub paragraph_ids: Option<Vec<Uuid>>,
    /// Override target language; defaults to novel target language.
    pub target_language: Option<String>,
    /// Override prompt version; defaults to current.
    pub prompt_version: Option<String>,
    /// Force re-translation even if cached.
    pub force: Option<bool>,
}

#[derive(Debug, Clone, Serialize)]
pub struct TranslateBatchResponse {
    pub chapter_id: Uuid,
    pub novel_id: Uuid,
    pub target_language: String,
    pub prompt_version: String,
    pub provider: String,
    pub model: String,
    pub total_requested: usize,
    pub translated_now: usize,
    pub reused_from_cache: usize,
    pub items: Vec<TranslationItemResponse>,
}
