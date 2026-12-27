use axum::{
    Json,
    http::StatusCode,
    response::{IntoResponse, Response},
};
use serde::Serialize;
use uuid::Uuid;

#[derive(Debug, thiserror::Error)]
pub enum AppError {
    #[error("Resource not found: {0}")]
    NotFound(String),
    #[error("Validation error: {0}")]
    Validation(String),
    #[error("Conflict: {0}")]
    Conflict(String),
    #[error("Bad request: {0}")]
    BadRequest(String),
    #[error("Upstream provider error: {0}")]
    Provider(String),
    #[error("Database error")]
    Database(#[from] sqlx::Error),
    #[error("Migration error")]
    Migration(#[from] sqlx::migrate::MigrateError),
    #[error("Internal error: {0}")]
    Internal(String),
}

#[derive(Serialize)]
pub struct ErrorResponse {
    pub error: ErrorBody,
}

#[derive(Serialize)]
pub struct ErrorBody {
    pub code: String,
    pub message: String,
    pub request_id: String,
}

impl AppError {
    pub fn status_code(&self) -> StatusCode {
        match self {
            AppError::NotFound(_) => StatusCode::NOT_FOUND,
            AppError::Validation(_) | AppError::BadRequest(_) => StatusCode::BAD_REQUEST,
            AppError::Conflict(_) => StatusCode::CONFLICT,
            AppError::Provider(_) => StatusCode::BAD_GATEWAY,
            AppError::Database(_) | AppError::Migration(_) | AppError::Internal(_) => {
                StatusCode::INTERNAL_SERVER_ERROR
            }
        }
    }

    pub fn code(&self) -> &'static str {
        match self {
            AppError::NotFound(_) => "not_found",
            AppError::Validation(_) => "validation_error",
            AppError::Conflict(_) => "conflict",
            AppError::BadRequest(_) => "bad_request",
            AppError::Provider(_) => "provider_error",
            AppError::Database(_) => "database_error",
            AppError::Migration(_) => "migration_error",
            AppError::Internal(_) => "internal_error",
        }
    }
}

impl IntoResponse for AppError {
    fn into_response(self) -> Response {
        let status = self.status_code();
        let request_id = Uuid::new_v4().to_string();
        // Log internal details; return safe message.
        match &self {
            AppError::Database(err) => {
                tracing::error!(request_id, error = %err, "database error");
            }
            AppError::Migration(err) => {
                tracing::error!(request_id, error = %err, "migration error");
            }
            AppError::Internal(msg) => {
                tracing::error!(request_id, error = %msg, "internal error");
            }
            AppError::Provider(msg) => {
                tracing::warn!(request_id, error = %msg, "provider error");
            }
            _ => {
                tracing::debug!(request_id, code = self.code(), message = %self, "request error");
            }
        }

        let message = match &self {
            AppError::Database(_) => "A database error occurred".to_string(),
            AppError::Migration(_) => "A database migration error occurred".to_string(),
            AppError::Internal(_) => "An internal error occurred".to_string(),
            _ => self.to_string(),
        };

        let body = ErrorResponse {
            error: ErrorBody {
                code: self.code().to_string(),
                message,
                request_id,
            },
        };
        (status, Json(body)).into_response()
    }
}

pub type AppResult<T> = Result<T, AppError>;
