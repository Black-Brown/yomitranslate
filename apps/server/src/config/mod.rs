use std::{env, net::SocketAddr};

use url::Url;

#[derive(Clone, Debug)]
pub struct AppConfig {
    pub database_url: String,
    pub server_host: String,
    pub server_port: u16,
    pub translation_provider: String,
    pub translation_timeout_secs: u64,
    pub translation_max_batch_size: usize,
    pub translation_max_text_chars: usize,
    pub translation_max_request_body_bytes: usize,
    pub ollama_base_url: String,
    pub ollama_model: String,
    pub deepseek_api_key: Option<String>,
    pub deepseek_base_url: String,
    pub deepseek_model: String,
    pub cors_allowed_origins: Vec<String>,
    /// Optional static bearer token for personal/private deployments.
    /// When set, all /api/v1 routes except /health require Authorization: Bearer <token>.
    pub api_access_token: Option<String>,
}

impl AppConfig {
    pub fn from_env() -> Result<Self, ConfigError> {
        let database_url = required("DATABASE_URL")?;
        let server_host = env::var("SERVER_HOST").unwrap_or_else(|_| "127.0.0.1".to_string());
        // Render/PAAS provide PORT; keep SERVER_PORT for local/explicit config.
        let server_port_raw = env::var("PORT")
            .ok()
            .filter(|v| !v.trim().is_empty())
            .or_else(|| env::var("SERVER_PORT").ok())
            .unwrap_or_else(|| "3000".to_string());
        let server_port = server_port_raw
            .parse::<u16>()
            .map_err(|_| ConfigError::Invalid("PORT/SERVER_PORT must be a valid port".into()))?;

        let translation_provider =
            env::var("TRANSLATION_PROVIDER").unwrap_or_else(|_| "ollama".to_string());
        if !matches!(
            translation_provider.as_str(),
            "ollama" | "deepseek" | "mock"
        ) {
            return Err(ConfigError::Invalid(
                "TRANSLATION_PROVIDER must be 'ollama', 'deepseek', or 'mock'".into(),
            ));
        }

        let translation_timeout_secs = parse_u64("TRANSLATION_TIMEOUT_SECS", 60)?;
        let translation_max_batch_size = parse_usize("TRANSLATION_MAX_BATCH_SIZE", 20)?;
        let translation_max_text_chars = parse_usize("TRANSLATION_MAX_TEXT_CHARS", 8000)?;
        let translation_max_request_body_bytes =
            parse_usize("TRANSLATION_MAX_REQUEST_BODY_BYTES", 1_048_576)?;

        let ollama_base_url =
            env::var("OLLAMA_BASE_URL").unwrap_or_else(|_| "http://localhost:11434".to_string());
        validate_url(&ollama_base_url, "OLLAMA_BASE_URL")?;

        let ollama_model = env::var("OLLAMA_MODEL").unwrap_or_else(|_| "qwen3:4b".to_string());
        let deepseek_api_key = env::var("DEEPSEEK_API_KEY").ok().and_then(|v| {
            let trimmed = v.trim().to_string();
            if trimmed.is_empty() {
                None
            } else {
                Some(trimmed)
            }
        });
        let deepseek_base_url = env::var("DEEPSEEK_BASE_URL")
            .unwrap_or_else(|_| "https://api.deepseek.com".to_string());
        validate_url(&deepseek_base_url, "DEEPSEEK_BASE_URL")?;
        let deepseek_model =
            env::var("DEEPSEEK_MODEL").unwrap_or_else(|_| "deepseek-chat".to_string());

        let cors_allowed_origins = env::var("CORS_ALLOWED_ORIGINS")
            .unwrap_or_else(|_| "http://localhost:3000,http://127.0.0.1:3000".to_string())
            .split(',')
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
            .collect::<Vec<_>>();

        let api_access_token = env::var("API_ACCESS_TOKEN").ok().and_then(|v| {
            let trimmed = v.trim().to_string();
            if trimmed.is_empty() {
                None
            } else {
                Some(trimmed)
            }
        });

        Ok(Self {
            database_url,
            server_host,
            server_port,
            translation_provider,
            translation_timeout_secs,
            translation_max_batch_size,
            translation_max_text_chars,
            translation_max_request_body_bytes,
            ollama_base_url,
            ollama_model,
            deepseek_api_key,
            deepseek_base_url,
            deepseek_model,
            cors_allowed_origins,
            api_access_token,
        })
    }

    pub fn socket_addr(&self) -> SocketAddr {
        format!("{}:{}", self.server_host, self.server_port)
            .parse()
            .unwrap_or_else(|_| SocketAddr::from(([127, 0, 0, 1], 3000)))
    }
}

fn required(name: &str) -> Result<String, ConfigError> {
    env::var(name).map_err(|_| ConfigError::Missing(name.to_string()))
}

fn parse_u64(name: &str, default: u64) -> Result<u64, ConfigError> {
    match env::var(name) {
        Ok(v) => v
            .parse::<u64>()
            .map_err(|_| ConfigError::Invalid(format!("{name} must be an integer"))),
        Err(_) => Ok(default),
    }
}

fn parse_usize(name: &str, default: usize) -> Result<usize, ConfigError> {
    match env::var(name) {
        Ok(v) => v
            .parse::<usize>()
            .map_err(|_| ConfigError::Invalid(format!("{name} must be an integer"))),
        Err(_) => Ok(default),
    }
}

fn validate_url(value: &str, name: &str) -> Result<(), ConfigError> {
    Url::parse(value).map_err(|_| ConfigError::Invalid(format!("{name} must be a valid URL")))?;
    Ok(())
}

#[derive(Debug, thiserror::Error)]
pub enum ConfigError {
    #[error("Missing required environment variable: {0}")]
    Missing(String),
    #[error("Invalid configuration: {0}")]
    Invalid(String),
}
