use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

#[derive(Debug, Clone, Serialize, Deserialize, sqlx::FromRow)]
pub struct Paragraph {
    pub id: Uuid,
    pub chapter_id: Uuid,
    pub ordinal: i32,
    pub source_text: String,
    pub content_hash: String,
    pub created_at: DateTime<Utc>,
}

#[derive(Debug, Clone, Serialize)]
pub struct ParagraphResponse {
    pub id: Uuid,
    pub chapter_id: Uuid,
    pub ordinal: i32,
    pub source_text: String,
    pub content_hash: String,
}

impl From<Paragraph> for ParagraphResponse {
    fn from(p: Paragraph) -> Self {
        Self {
            id: p.id,
            chapter_id: p.chapter_id,
            ordinal: p.ordinal,
            source_text: p.source_text,
            content_hash: p.content_hash,
        }
    }
}
