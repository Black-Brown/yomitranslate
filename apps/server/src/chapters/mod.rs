use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

#[derive(Debug, Clone, Serialize, Deserialize, sqlx::FromRow)]
pub struct Chapter {
    pub id: Uuid,
    pub novel_id: Uuid,
    pub chapter_number: Option<i32>,
    pub title: Option<String>,
    pub source_url: String,
    pub content_hash: String,
    pub created_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct CreateChapterInput {
    pub chapter_number: Option<i32>,
    pub title: Option<String>,
    pub source_url: String,
    pub paragraphs: Vec<ChapterParagraphInput>,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct ChapterParagraphInput {
    pub ordinal: i32,
    pub source_text: String,
}

#[derive(Debug, Clone, Serialize)]
pub struct ChapterResponse {
    pub id: Uuid,
    pub novel_id: Uuid,
    pub chapter_number: Option<i32>,
    pub title: Option<String>,
    pub source_url: String,
    pub content_hash: String,
    pub created_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
    pub paragraph_count: i64,
}

#[derive(Debug, Clone, Serialize)]
pub struct ChapterSummaryResponse {
    pub id: Uuid,
    pub novel_id: Uuid,
    pub chapter_number: Option<i32>,
    pub title: Option<String>,
    pub source_url: String,
    pub content_hash: String,
    pub created_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
}

impl From<Chapter> for ChapterSummaryResponse {
    fn from(c: Chapter) -> Self {
        Self {
            id: c.id,
            novel_id: c.novel_id,
            chapter_number: c.chapter_number,
            title: c.title,
            source_url: c.source_url,
            content_hash: c.content_hash,
            created_at: c.created_at,
            updated_at: c.updated_at,
        }
    }
}
