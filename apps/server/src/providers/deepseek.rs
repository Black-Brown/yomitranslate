use async_trait::async_trait;
use reqwest::Client;
use serde_json::json;
use std::time::Duration;

use super::{
    ProviderError, ProviderStatus, TranslatedItem, TranslationProvider, TranslationRequest,
    parse_translations_json,
};

#[derive(Clone)]
pub struct DeepSeekProvider {
    base_url: String,
    api_key: String,
    model: String,
    client: Client,
}

impl DeepSeekProvider {
    pub fn new(base_url: String, api_key: String, model: String, timeout_secs: u64) -> Self {
        let client = Client::builder()
            .timeout(Duration::from_secs(timeout_secs))
            .build()
            .expect("failed to build reqwest client");
        Self {
            base_url: base_url.trim_end_matches('/').to_string(),
            api_key,
            model,
            client,
        }
    }

    fn chat_url(&self) -> String {
        format!("{}/chat/completions", self.base_url)
    }
}

#[async_trait]
impl TranslationProvider for DeepSeekProvider {
    fn name(&self) -> &str {
        "deepseek"
    }

    fn model(&self) -> &str {
        &self.model
    }

    async fn translate(
        &self,
        request: TranslationRequest,
    ) -> Result<Vec<TranslatedItem>, ProviderError> {
        let expected_ids: Vec<String> = request.items.iter().map(|i| i.id.clone()).collect();

        let body = json!({
            "model": self.model,
            "temperature": 0.2,
            "response_format": { "type": "json_object" },
            "messages": [
                {"role": "system", "content": request.system_prompt},
                {"role": "user", "content": request.user_prompt}
            ]
        });

        let resp = self
            .client
            .post(self.chat_url())
            .bearer_auth(&self.api_key)
            .json(&body)
            .send()
            .await
            .map_err(|e| {
                if e.is_timeout() {
                    ProviderError::Timeout(format!("DeepSeek request timed out: {e}"))
                } else if e.is_connect() {
                    ProviderError::Unavailable(format!("Cannot connect to DeepSeek: {e}"))
                } else {
                    ProviderError::Request(format!("DeepSeek request failed: {e}"))
                }
            })?;

        let status = resp.status();
        let text = resp.text().await.map_err(|e| {
            ProviderError::InvalidResponse(format!("Failed to read DeepSeek response: {e}"))
        })?;

        if !status.is_success() {
            // Don't leak the key; body from provider is safe to include.
            return Err(match status.as_u16() {
                401 | 403 => ProviderError::Config(format!(
                    "DeepSeek authentication/authorization failed (HTTP {status}). Check DEEPSEEK_API_KEY."
                )),
                429 => ProviderError::Request(format!(
                    "DeepSeek rate limit exceeded (HTTP 429): {text}"
                )),
                500..=599 => ProviderError::Unavailable(format!(
                    "DeepSeek server error (HTTP {status}): {text}"
                )),
                _ => ProviderError::Request(format!("DeepSeek returned HTTP {status}: {text}")),
            });
        }

        let data: serde_json::Value = serde_json::from_str(&text).map_err(|e| {
            ProviderError::InvalidResponse(format!("DeepSeek response was not JSON: {e}"))
        })?;

        let content = data
            .get("choices")
            .and_then(|c| c.get(0))
            .and_then(|c| c.get("message"))
            .and_then(|m| m.get("content"))
            .and_then(|c| c.as_str())
            .ok_or_else(|| {
                ProviderError::InvalidResponse(
                    "DeepSeek response missing choices[0].message.content".to_string(),
                )
            })?;

        parse_translations_json(content, &expected_ids)
    }

    async fn status(&self) -> ProviderStatus {
        // Light check: we don't call the paid API. Just validate config presence.
        if self.api_key.trim().is_empty() {
            return ProviderStatus {
                provider: self.name().to_string(),
                model: self.model.clone(),
                available: false,
                message: "DEEPSEEK_API_KEY is not configured.".to_string(),
            };
        }
        ProviderStatus {
            provider: self.name().to_string(),
            model: self.model.clone(),
            available: true,
            message: "DeepSeek is configured. API key presence verified (no live call made)."
                .to_string(),
        }
    }
}
