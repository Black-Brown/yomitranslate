use async_trait::async_trait;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TranslationItem {
    pub id: String,
    pub source_text: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TranslatedItem {
    pub id: String,
    pub translated_text: String,
}

#[derive(Debug, Clone)]
pub struct TranslationRequest {
    pub source_language: String,
    pub target_language: String,
    pub system_prompt: String,
    pub user_prompt: String,
    pub items: Vec<TranslationItem>,
}

#[derive(Debug, Clone, Serialize)]
pub struct ProviderStatus {
    pub provider: String,
    pub model: String,
    pub available: bool,
    pub message: String,
}

#[derive(Debug, thiserror::Error)]
pub enum ProviderError {
    #[error("Provider unavailable: {0}")]
    Unavailable(String),
    #[error("Provider request failed: {0}")]
    Request(String),
    #[error("Provider response invalid: {0}")]
    InvalidResponse(String),
    #[error("Provider timeout: {0}")]
    Timeout(String),
    #[error("Provider configuration error: {0}")]
    Config(String),
}

#[async_trait]
pub trait TranslationProvider: Send + Sync {
    fn name(&self) -> &str;
    fn model(&self) -> &str;
    async fn translate(
        &self,
        request: TranslationRequest,
    ) -> Result<Vec<TranslatedItem>, ProviderError>;
    async fn status(&self) -> ProviderStatus;
}

/// Parse a provider JSON response of the form {"translations":[{"id":"...","text":"..."}, ...]}
/// Accepts minor variations (translated_text/text/translation).
pub fn parse_translations_json(
    raw: &str,
    expected_ids: &[String],
) -> Result<Vec<TranslatedItem>, ProviderError> {
    // Try to extract JSON object if the model wrapped it in text.
    let json_str = extract_json_object(raw).unwrap_or_else(|| raw.trim().to_string());
    let value: serde_json::Value = serde_json::from_str(&json_str).map_err(|e| {
        ProviderError::InvalidResponse(format!(
            "JSON parse error: {e}. Raw: {}",
            truncate(raw, 500)
        ))
    })?;

    let arr = value
        .get("translations")
        .and_then(|v| v.as_array())
        .ok_or_else(|| {
            ProviderError::InvalidResponse("Missing 'translations' array".to_string())
        })?;

    let mut out = Vec::with_capacity(arr.len());
    for item in arr {
        let id = item
            .get("id")
            .and_then(|v| v.as_str())
            .ok_or_else(|| ProviderError::InvalidResponse("Item missing string 'id'".to_string()))?
            .to_string();
        let text = item
            .get("text")
            .or_else(|| item.get("translated_text"))
            .or_else(|| item.get("translation"))
            .and_then(|v| v.as_str())
            .ok_or_else(|| {
                ProviderError::InvalidResponse(format!("Item {id} missing string 'text'"))
            })?
            .to_string();
        out.push(TranslatedItem {
            id,
            translated_text: text,
        });
    }

    // Validate completeness and no unknown IDs.
    let expected: std::collections::HashSet<&str> =
        expected_ids.iter().map(|s| s.as_str()).collect();
    let got: std::collections::HashSet<&str> = out.iter().map(|t| t.id.as_str()).collect();

    let missing: Vec<&&str> = expected.iter().filter(|id| !got.contains(**id)).collect();
    if !missing.is_empty() {
        return Err(ProviderError::InvalidResponse(format!(
            "Missing translations for ids: {}",
            missing.iter().map(|s| **s).collect::<Vec<_>>().join(", ")
        )));
    }
    let extra: Vec<&&str> = got.iter().filter(|id| !expected.contains(**id)).collect();
    if !extra.is_empty() {
        return Err(ProviderError::InvalidResponse(format!(
            "Unknown ids in response: {}",
            extra.iter().map(|s| **s).collect::<Vec<_>>().join(", ")
        )));
    }

    // Reorder to match expected order.
    let mut by_id: std::collections::HashMap<String, String> =
        out.into_iter().map(|t| (t.id, t.translated_text)).collect();
    let ordered = expected_ids
        .iter()
        .map(|id| TranslatedItem {
            id: id.clone(),
            translated_text: by_id.remove(id).unwrap_or_default(),
        })
        .collect();
    Ok(ordered)
}

fn extract_json_object(raw: &str) -> Option<String> {
    let trimmed = raw.trim();
    if trimmed.starts_with('{') && trimmed.ends_with('}') {
        return Some(trimmed.to_string());
    }
    // Find first '{' and last '}'
    let start = trimmed.find('{')?;
    let end = trimmed.rfind('}')?;
    if end > start {
        Some(trimmed[start..=end].to_string())
    } else {
        None
    }
}

fn truncate(s: &str, max: usize) -> String {
    if s.len() <= max {
        s.to_string()
    } else {
        format!("{}...", &s[..max])
    }
}

pub mod deepseek;
pub mod mock;
pub mod ollama;

pub use deepseek::DeepSeekProvider;
pub use mock::MockProvider;
pub use ollama::OllamaProvider;
