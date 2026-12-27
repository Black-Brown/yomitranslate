use async_trait::async_trait;
use reqwest::Client;
use serde_json::json;
use std::time::Duration;

use super::{
    ProviderError, ProviderStatus, TranslatedItem, TranslationProvider, TranslationRequest,
    parse_translations_json,
};

#[derive(Clone)]
pub struct OllamaProvider {
    base_url: String,
    model: String,
    client: Client,
}

impl OllamaProvider {
    pub fn new(base_url: String, model: String, timeout_secs: u64) -> Self {
        let client = Client::builder()
            .timeout(Duration::from_secs(timeout_secs))
            .build()
            .expect("failed to build reqwest client");
        Self {
            base_url: base_url.trim_end_matches('/').to_string(),
            model,
            client,
        }
    }

    fn tags_url(&self) -> String {
        format!("{}/api/tags", self.base_url)
    }

    fn chat_url(&self) -> String {
        format!("{}/api/chat", self.base_url)
    }
}

#[async_trait]
impl TranslationProvider for OllamaProvider {
    fn name(&self) -> &str {
        "ollama"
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
            "stream": false,
            "format": "json",
            "options": {
                "temperature": 0.2
            },
            "messages": [
                {"role": "system", "content": request.system_prompt},
                {"role": "user", "content": request.user_prompt}
            ]
        });

        let resp = self
            .client
            .post(self.chat_url())
            .json(&body)
            .send()
            .await
            .map_err(|e| {
                if e.is_timeout() {
                    ProviderError::Timeout(format!("Ollama request timed out: {e}"))
                } else if e.is_connect() {
                    ProviderError::Unavailable(format!(
                        "Cannot connect to Ollama at {}. Is Ollama running? ({e})",
                        self.base_url
                    ))
                } else {
                    ProviderError::Request(format!("Ollama request failed: {e}"))
                }
            })?;

        if !resp.status().is_success() {
            let status = resp.status();
            let text = resp.text().await.unwrap_or_default();
            // Common case: model not found.
            if status.as_u16() == 404 {
                return Err(ProviderError::Unavailable(format!(
                    "Ollama model '{}' not found or endpoint unavailable. Pull it with `ollama pull {}`. Details: {}",
                    self.model, self.model, text
                )));
            }
            return Err(ProviderError::Request(format!(
                "Ollama returned HTTP {status}: {text}"
            )));
        }

        let data: serde_json::Value = resp.json().await.map_err(|e| {
            ProviderError::InvalidResponse(format!("Ollama response was not JSON: {e}"))
        })?;

        let content = data
            .get("message")
            .and_then(|m| m.get("content"))
            .and_then(|c| c.as_str())
            .ok_or_else(|| {
                ProviderError::InvalidResponse(
                    "Ollama response missing message.content".to_string(),
                )
            })?;

        parse_translations_json(content, &expected_ids)
    }

    async fn status(&self) -> ProviderStatus {
        let resp = match self.client.get(self.tags_url()).send().await {
            Ok(r) => r,
            Err(e) => {
                return ProviderStatus {
                    provider: self.name().to_string(),
                    model: self.model.clone(),
                    available: false,
                    message: format!(
                        "Cannot reach Ollama at {}: {e}. Start Ollama and ensure the model is pulled.",
                        self.base_url
                    ),
                };
            }
        };

        if !resp.status().is_success() {
            return ProviderStatus {
                provider: self.name().to_string(),
                model: self.model.clone(),
                available: false,
                message: format!("Ollama responded with HTTP {}", resp.status()),
            };
        }

        let data: serde_json::Value = match resp.json().await {
            Ok(v) => v,
            Err(e) => {
                return ProviderStatus {
                    provider: self.name().to_string(),
                    model: self.model.clone(),
                    available: false,
                    message: format!("Failed to parse Ollama tags response: {e}"),
                };
            }
        };

        let models = data
            .get("models")
            .and_then(|m| m.as_array())
            .cloned()
            .unwrap_or_default();
        let found = models.iter().any(|m| {
            m.get("name")
                .and_then(|n| n.as_str())
                .map(|n| n == self.model || n.starts_with(&format!("{}:", self.model)))
                .unwrap_or(false)
        });

        if found {
            ProviderStatus {
                provider: self.name().to_string(),
                model: self.model.clone(),
                available: true,
                message: "Ollama is reachable and the configured model is available.".to_string(),
            }
        } else {
            let names: Vec<String> = models
                .iter()
                .filter_map(|m| {
                    m.get("name")
                        .and_then(|n| n.as_str())
                        .map(|s| s.to_string())
                })
                .take(10)
                .collect();
            ProviderStatus {
                provider: self.name().to_string(),
                model: self.model.clone(),
                available: false,
                message: format!(
                    "Ollama is reachable but model '{}' was not found. Run `ollama pull {}`. Available models: {}",
                    self.model,
                    self.model,
                    if names.is_empty() {
                        "(none)".to_string()
                    } else {
                        names.join(", ")
                    }
                ),
            }
        }
    }
}
