use std::collections::HashSet;

use sqlx::PgPool;
use uuid::Uuid;

use crate::{
    app::AppState,
    errors::{AppError, AppResult},
    prompts,
    providers::{TranslationItem, TranslationRequest},
    repositories,
    translation::{
        ChapterTranslationsResponse, TranslateBatchRequest, TranslateBatchResponse,
        TranslationItemResponse,
    },
};

pub async fn get_chapter_translations(
    pool: &PgPool,
    chapter_id: Uuid,
    target_language_override: Option<String>,
    prompt_version_override: Option<String>,
    provider: &str,
    model: &str,
) -> AppResult<ChapterTranslationsResponse> {
    let chapter = repositories::chapters::get_chapter(pool, chapter_id).await?;
    let novel = repositories::novels::get_novel(pool, chapter.novel_id).await?;

    let target_language = target_language_override.unwrap_or(novel.target_language.clone());
    let prompt_version =
        prompt_version_override.unwrap_or_else(|| prompts::PROMPT_VERSION.to_string());

    let rows = repositories::translations::get_paragraphs_with_translations(
        pool,
        chapter_id,
        &target_language,
        &prompt_version,
        provider,
        model,
    )
    .await?;

    let items: Vec<TranslationItemResponse> = rows
        .into_iter()
        .map(|r| {
            let cached = r.translated_text.is_some();
            TranslationItemResponse {
                paragraph_id: r.paragraph_id,
                ordinal: r.ordinal,
                source_text: r.source_text,
                source_hash: r.source_hash,
                translated_text: r.translated_text,
                provider: r.provider,
                model: r.model,
                prompt_version: r.prompt_version,
                cached,
            }
        })
        .collect();

    let translated_paragraphs = items.iter().filter(|i| i.translated_text.is_some()).count();

    Ok(ChapterTranslationsResponse {
        chapter_id,
        novel_id: chapter.novel_id,
        target_language,
        prompt_version,
        total_paragraphs: items.len(),
        translated_paragraphs,
        items,
    })
}

pub async fn translate_batch(
    state: &AppState,
    req: TranslateBatchRequest,
) -> AppResult<TranslateBatchResponse> {
    let pool = &state.db;
    let chapter = repositories::chapters::get_chapter(pool, req.chapter_id).await?;
    let novel = repositories::novels::get_novel(pool, chapter.novel_id).await?;

    let target_language = req
        .target_language
        .clone()
        .unwrap_or_else(|| novel.target_language.clone());
    let prompt_version = req
        .prompt_version
        .clone()
        .unwrap_or_else(|| prompts::PROMPT_VERSION.to_string());
    let force = req.force.unwrap_or(false);

    if target_language.trim().is_empty() || target_language.len() > 16 {
        return Err(AppError::Validation("target_language is invalid".into()));
    }
    if prompt_version.trim().is_empty() || prompt_version.len() > 64 {
        return Err(AppError::Validation("prompt_version is invalid".into()));
    }
    if let Some(ids) = &req.paragraph_ids
        && ids.len() > 1000
    {
        return Err(AppError::Validation(
            "paragraph_ids is too large (max 1000)".into(),
        ));
    }

    let provider_name = state.provider.name().to_string();
    let model_name = state.provider.model().to_string();

    let rows = repositories::translations::get_paragraphs_with_translations(
        pool,
        chapter.id,
        &target_language,
        &prompt_version,
        &provider_name,
        &model_name,
    )
    .await?;

    if rows.is_empty() {
        return Err(AppError::Validation(
            "Chapter has no paragraphs to translate".into(),
        ));
    }

    let requested_ids: Option<HashSet<Uuid>> = req
        .paragraph_ids
        .as_ref()
        .map(|ids| ids.iter().copied().collect());

    // Validate requested IDs belong to chapter.
    if let Some(ref ids) = requested_ids {
        let chapter_ids: HashSet<Uuid> = rows.iter().map(|r| r.paragraph_id).collect();
        let unknown: Vec<String> = ids
            .iter()
            .filter(|id| !chapter_ids.contains(id))
            .map(|id| id.to_string())
            .collect();
        if !unknown.is_empty() {
            return Err(AppError::Validation(format!(
                "Some paragraph_ids do not belong to chapter {}: {}",
                chapter.id,
                unknown.join(", ")
            )));
        }
    }

    // Select rows to consider (preserve order).
    let selected: Vec<_> = rows
        .iter()
        .filter(|r| {
            requested_ids
                .as_ref()
                .map(|ids| ids.contains(&r.paragraph_id))
                .unwrap_or(true)
        })
        .collect();

    if selected.is_empty() {
        return Err(AppError::Validation(
            "No matching paragraphs found for the request".into(),
        ));
    }

    let max_batch = state.config.translation_max_batch_size.max(1);
    // Hard safety cap only. The service already processes in chunks of `max_batch`.
    // Keep this generous; the userscript should still batch for UX/timeouts.
    let hard_cap = 1000usize;
    if selected.len() > hard_cap {
        return Err(AppError::Validation(format!(
            "Too many paragraphs requested at once ({}). Max allowed is {}. Translate in smaller batches.",
            selected.len(),
            hard_cap
        )));
    }

    // Determine which need translation.
    let mut pending: Vec<&repositories::translations::ParagraphWithTranslationRow> = Vec::new();
    let mut reused = 0usize;

    for row in &selected {
        let has_cache = row.translated_text.is_some();
        if has_cache && !force {
            reused += 1;
        } else {
            pending.push(*row);
        }
    }

    let glossary = repositories::glossary::list_glossary(pool, novel.id).await?;

    let mut translated_now = 0usize;

    // Process pending in chunks to respect provider limits.
    for chunk in pending.chunks(max_batch) {
        // Check cache again just before calling provider (handles concurrent requests).
        let mut to_send: Vec<TranslationItem> = Vec::new();
        let mut chunk_reused: Vec<Uuid> = Vec::new();
        for row in chunk {
            if !force
                && let Some(_existing) = repositories::translations::find_translation(
                    pool,
                    row.paragraph_id,
                    &target_language,
                    &prompt_version,
                    &provider_name,
                    &model_name,
                )
                .await?
            {
                // Someone else translated it meanwhile.
                chunk_reused.push(row.paragraph_id);
                continue;
            }

            // Enforce per-item size limit.
            let char_count = row.source_text.chars().count();
            let max_chars = state.config.translation_max_text_chars;
            if char_count > max_chars {
                return Err(AppError::Validation(format!(
                    "Paragraph {} exceeds max size ({} chars > {})",
                    row.paragraph_id, char_count, max_chars
                )));
            }

            to_send.push(TranslationItem {
                id: row.paragraph_id.to_string(),
                source_text: row.source_text.clone(),
            });
        }

        reused += chunk_reused.len();
        if to_send.is_empty() {
            continue;
        }

        let items_for_prompt: Vec<(String, String)> = to_send
            .iter()
            .map(|i| (i.id.clone(), i.source_text.clone()))
            .collect();
        let system_prompt = prompts::build_system_prompt();
        let user_prompt = prompts::build_user_prompt(
            &novel.source_language,
            &target_language,
            &glossary,
            &items_for_prompt,
        );

        let request = TranslationRequest {
            source_language: novel.source_language.clone(),
            target_language: target_language.clone(),
            system_prompt,
            user_prompt,
            items: to_send.clone(),
        };

        let translated = state
            .provider
            .translate(request)
            .await
            .map_err(|e| AppError::Provider(format!("{}: {}", state.provider.name(), e)))?;

        // Persist results. Validate no empty translations.
        for item in translated {
            if item.translated_text.trim().is_empty() {
                return Err(AppError::Provider(format!(
                    "Provider returned empty translation for paragraph {}",
                    item.id
                )));
            }
            let paragraph_id = Uuid::parse_str(&item.id).map_err(|_| {
                AppError::Provider(format!(
                    "Provider returned invalid paragraph id: {}",
                    item.id
                ))
            })?;

            repositories::translations::upsert_translation(
                pool,
                paragraph_id,
                &target_language,
                &item.translated_text,
                &provider_name,
                &model_name,
                &prompt_version,
            )
            .await?;
            translated_now += 1;
        }
    }

    // Return full chapter state for the requested scope.
    let all = repositories::translations::get_paragraphs_with_translations(
        pool,
        chapter.id,
        &target_language,
        &prompt_version,
        &provider_name,
        &model_name,
    )
    .await?;

    let selected_set: Option<HashSet<Uuid>> = requested_ids;
    let items: Vec<TranslationItemResponse> = all
        .into_iter()
        .filter(|r| {
            selected_set
                .as_ref()
                .map(|ids| ids.contains(&r.paragraph_id))
                .unwrap_or(true)
        })
        .map(|r| {
            let cached = r.translated_text.is_some();
            TranslationItemResponse {
                paragraph_id: r.paragraph_id,
                ordinal: r.ordinal,
                source_text: r.source_text,
                source_hash: r.source_hash,
                translated_text: r.translated_text,
                provider: r.provider,
                model: r.model,
                prompt_version: r.prompt_version,
                cached,
            }
        })
        .collect();

    Ok(TranslateBatchResponse {
        chapter_id: chapter.id,
        novel_id: novel.id,
        target_language,
        prompt_version,
        provider: provider_name,
        model: model_name,
        total_requested: items.len(),
        translated_now,
        reused_from_cache: reused,
        items,
    })
}
