use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

#[derive(Debug, Clone, Serialize, Deserialize, sqlx::FromRow)]
pub struct Novel {
    pub id: Uuid,
    pub title: String,
    pub source_url: String,
    pub source_language: String,
    pub target_language: String,
    pub created_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct CreateNovelInput {
    pub title: String,
    pub source_url: String,
    pub source_language: Option<String>,
    pub target_language: Option<String>,
}

#[derive(Debug, Clone, Serialize)]
pub struct NovelResponse {
    pub id: Uuid,
    pub title: String,
    pub source_url: String,
    pub source_language: String,
    pub target_language: String,
    pub created_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
}

impl From<Novel> for NovelResponse {
    fn from(n: Novel) -> Self {
        Self {
            id: n.id,
            title: n.title,
            source_url: n.source_url,
            source_language: n.source_language,
            target_language: n.target_language,
            created_at: n.created_at,
            updated_at: n.updated_at,
        }
    }
}
