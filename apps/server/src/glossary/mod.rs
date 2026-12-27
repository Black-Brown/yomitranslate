use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

#[derive(Debug, Clone, Serialize, Deserialize, sqlx::FromRow)]
pub struct GlossaryEntry {
    pub id: Uuid,
    pub novel_id: Uuid,
    pub source_term: String,
    pub translated_term: String,
    pub description: Option<String>,
    pub category: Option<String>,
    pub created_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct UpsertGlossaryInput {
    pub source_term: String,
    pub translated_term: String,
    pub description: Option<String>,
    pub category: Option<String>,
}

#[derive(Debug, Clone, Serialize)]
pub struct GlossaryEntryResponse {
    pub id: Uuid,
    pub novel_id: Uuid,
    pub source_term: String,
    pub translated_term: String,
    pub description: Option<String>,
    pub category: Option<String>,
    pub created_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
}

impl From<GlossaryEntry> for GlossaryEntryResponse {
    fn from(g: GlossaryEntry) -> Self {
        Self {
            id: g.id,
            novel_id: g.novel_id,
            source_term: g.source_term,
            translated_term: g.translated_term,
            description: g.description,
            category: g.category,
            created_at: g.created_at,
            updated_at: g.updated_at,
        }
    }
}
