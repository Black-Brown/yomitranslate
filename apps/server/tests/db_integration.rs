//! Integration tests that require a real PostgreSQL database.
//! Run with:
//!   $env:DATABASE_URL="postgres://yomi:yomi@localhost:5432/yomitranslate_test"; cargo test --test db_integration
//! These tests are ignored by default so `cargo test` passes without Docker/DB.

use sqlx::postgres::PgPoolOptions;
use uuid::Uuid;

fn database_url() -> Option<String> {
    std::env::var("TEST_DATABASE_URL")
        .ok()
        .or_else(|| std::env::var("DATABASE_URL").ok())
        .filter(|s| !s.trim().is_empty())
}

async fn setup_pool() -> sqlx::PgPool {
    let url = database_url().expect("TEST_DATABASE_URL or DATABASE_URL must be set");
    let pool = PgPoolOptions::new()
        .max_connections(5)
        .connect(&url)
        .await
        .expect("connect db");
    sqlx::migrate!("../../migrations")
        .run(&pool)
        .await
        .expect("migrations");
    pool
}

#[tokio::test]
#[ignore = "requires PostgreSQL (set TEST_DATABASE_URL)"]
async fn db_migrations_and_novel_chapter_flow() {
    let pool = setup_pool().await;

    // Create novel
    let novel_id: Uuid = sqlx::query_scalar(
        "INSERT INTO novels (title, source_url, source_language, target_language) VALUES ($1,$2,'ja','es') RETURNING id",
    )
    .bind("Test Novel")
    .bind(format!("https://example.com/{}", Uuid::new_v4()))
    .fetch_one(&pool)
    .await
    .unwrap();

    // Create chapter
    let chapter_id: Uuid = sqlx::query_scalar(
        "INSERT INTO chapters (novel_id, chapter_number, title, source_url, content_hash) VALUES ($1,1,'Cap 1',$2,'hash1') RETURNING id",
    )
    .bind(novel_id)
    .bind(format!("https://example.com/ch/{}", Uuid::new_v4()))
    .fetch_one(&pool)
    .await
    .unwrap();

    // Insert paragraphs
    for (i, text) in ["こんにちは", "世界"].iter().enumerate() {
        sqlx::query(
            "INSERT INTO paragraphs (chapter_id, ordinal, source_text, content_hash) VALUES ($1,$2,$3,$4)",
        )
        .bind(chapter_id)
        .bind(i as i32)
        .bind(*text)
        .bind(format!("h{i}"))
        .execute(&pool)
        .await
        .unwrap();
    }

    let count: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM paragraphs WHERE chapter_id=$1")
        .bind(chapter_id)
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(count, 2);

    // Upsert translation
    let paragraph_id: Uuid = sqlx::query_scalar(
        "SELECT id FROM paragraphs WHERE chapter_id=$1 ORDER BY ordinal ASC LIMIT 1",
    )
    .bind(chapter_id)
    .fetch_one(&pool)
    .await
    .unwrap();

    sqlx::query(
        "INSERT INTO translations (paragraph_id, target_language, translated_text, provider, model, prompt_version) VALUES ($1,'es','Hola','mock','mock-model','v1')",
    )
    .bind(paragraph_id)
    .execute(&pool)
    .await
    .unwrap();

    // Cache hit / uniqueness
    let tcount: i64 = sqlx::query_scalar(
        "SELECT COUNT(*) FROM translations WHERE paragraph_id=$1 AND target_language='es' AND prompt_version='v1'",
    )
    .bind(paragraph_id)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(tcount, 1);

    // Glossary
    sqlx::query(
        "INSERT INTO glossary_entries (novel_id, source_term, translated_term) VALUES ($1,'勇者','Héroe') ON CONFLICT (novel_id, source_term) DO UPDATE SET translated_term=EXCLUDED.translated_term",
    )
    .bind(novel_id)
    .execute(&pool)
    .await
    .unwrap();
    let gcount: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM glossary_entries WHERE novel_id=$1")
        .bind(novel_id)
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(gcount, 1);
}

#[tokio::test]
#[ignore = "requires PostgreSQL (set TEST_DATABASE_URL)"]
async fn db_unique_constraints() {
    let pool = setup_pool().await;
    let url = format!("https://example.com/{}", Uuid::new_v4());
    let novel_id: Uuid =
        sqlx::query_scalar("INSERT INTO novels (title, source_url) VALUES ('N',$1) RETURNING id")
            .bind(&url)
            .fetch_one(&pool)
            .await
            .unwrap();

    // duplicate novel (source_url,target_language) should conflict
    let dup = sqlx::query("INSERT INTO novels (title, source_url) VALUES ('N2',$1)")
        .bind(&url)
        .execute(&pool)
        .await;
    assert!(dup.is_err());

    let chapter_id: Uuid = sqlx::query_scalar(
        "INSERT INTO chapters (novel_id, source_url, content_hash) VALUES ($1,$2,'h') RETURNING id",
    )
    .bind(novel_id)
    .bind(format!("https://example.com/c/{}", Uuid::new_v4()))
    .fetch_one(&pool)
    .await
    .unwrap();

    sqlx::query("INSERT INTO paragraphs (chapter_id, ordinal, source_text, content_hash) VALUES ($1,0,'a','ha')")
        .bind(chapter_id).execute(&pool).await.unwrap();
    let dup_p = sqlx::query("INSERT INTO paragraphs (chapter_id, ordinal, source_text, content_hash) VALUES ($1,0,'b','hb')")
        .bind(chapter_id).execute(&pool).await;
    assert!(dup_p.is_err());
}
#[tokio::test]
#[ignore = "requires PostgreSQL (set TEST_DATABASE_URL)"]
async fn db_allows_repeated_paragraph_text_and_cache_is_provider_model_scoped() {
    let pool = setup_pool().await;

    let suffix = Uuid::new_v4();
    let novel_id: Uuid = sqlx::query_scalar(
        "INSERT INTO novels (title, source_url, source_language, target_language) VALUES ('N',$1,'ja','es') RETURNING id",
    )
    .bind(format!("https://example.com/repeat-{suffix}"))
    .fetch_one(&pool)
    .await
    .unwrap();

    let chapter_id: Uuid = sqlx::query_scalar(
        "INSERT INTO chapters (novel_id, chapter_number, title, source_url, content_hash) VALUES ($1,1,'Cap',$2,'h') RETURNING id",
    )
    .bind(novel_id)
    .bind(format!("https://example.com/repeat-{suffix}/c1"))
    .fetch_one(&pool)
    .await
    .unwrap();

    // Same text at different ordinals must be allowed (regression for old UNIQUE(chapter_id, content_hash)).
    for (i, text) in ["同じ", "同じ"].iter().enumerate() {
        sqlx::query("INSERT INTO paragraphs (chapter_id, ordinal, source_text, content_hash) VALUES ($1,$2,$3,$4)")
            .bind(chapter_id).bind(i as i32).bind(*text).bind("samehash".to_string())
            .execute(&pool).await.unwrap();
    }
    let pcount: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM paragraphs WHERE chapter_id=$1")
        .bind(chapter_id)
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(pcount, 2);

    let paragraph_id: Uuid = sqlx::query_scalar(
        "SELECT id FROM paragraphs WHERE chapter_id=$1 ORDER BY ordinal ASC LIMIT 1",
    )
    .bind(chapter_id)
    .fetch_one(&pool)
    .await
    .unwrap();

    // Same paragraph+lang+prompt but different provider/model must be stored separately.
    sqlx::query("INSERT INTO translations (paragraph_id, target_language, translated_text, provider, model, prompt_version) VALUES ($1,'es','A','ollama','qwen3:4b','v1')")
        .bind(paragraph_id).execute(&pool).await.unwrap();
    sqlx::query("INSERT INTO translations (paragraph_id, target_language, translated_text, provider, model, prompt_version) VALUES ($1,'es','B','deepseek','deepseek-chat','v1')")
        .bind(paragraph_id).execute(&pool).await.unwrap();

    let tcount: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM translations WHERE paragraph_id=$1")
        .bind(paragraph_id)
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(tcount, 2);
}
