use async_trait::async_trait;

use super::{
    ProviderError, ProviderStatus, TranslatedItem, TranslationProvider, TranslationRequest,
};

/// Mock provider for tests and local development without external AI.
#[derive(Clone)]
pub struct MockProvider {
    pub model: String,
    pub fail: bool,
}

impl MockProvider {
    pub fn new() -> Self {
        Self {
            model: "mock-model".to_string(),
            fail: false,
        }
    }
}

impl Default for MockProvider {
    fn default() -> Self {
        Self::new()
    }
}

#[async_trait]
impl TranslationProvider for MockProvider {
    fn name(&self) -> &str {
        "mock"
    }

    fn model(&self) -> &str {
        &self.model
    }

    async fn translate(
        &self,
        request: TranslationRequest,
    ) -> Result<Vec<TranslatedItem>, ProviderError> {
        if self.fail {
            return Err(ProviderError::Request("mock failure".to_string()));
        }
        Ok(request
            .items
            .into_iter()
            .map(|item| TranslatedItem {
                id: item.id,
                translated_text: format!("[ES] {}", item.source_text),
            })
            .collect())
    }

    async fn status(&self) -> ProviderStatus {
        ProviderStatus {
            provider: "mock".to_string(),
            model: self.model.clone(),
            available: !self.fail,
            message: "Mock provider".to_string(),
        }
    }
}
