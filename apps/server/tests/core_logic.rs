use yomitranslate_server::prompts;
use yomitranslate_server::providers::{
    ProviderError, TranslationItem, TranslationRequest, parse_translations_json,
};
use yomitranslate_server::repositories::{chapter_content_hash, sha256_hex};

#[test]
fn sha256_is_stable() {
    let a = sha256_hex("hola");
    let b = sha256_hex("hola");
    let c = sha256_hex("hola!");
    assert_eq!(a, b);
    assert_ne!(a, c);
    assert_eq!(a.len(), 64);
}

#[test]
fn chapter_hash_changes_when_order_or_text_changes() {
    let p1 = vec![(0, "uno".to_string()), (1, "dos".to_string())];
    let p2 = vec![(0, "uno".to_string()), (1, "dos!".to_string())];
    let p3 = vec![(1, "dos".to_string()), (0, "uno".to_string())];
    assert_eq!(chapter_content_hash(&p1), chapter_content_hash(&p1));
    assert_ne!(chapter_content_hash(&p1), chapter_content_hash(&p2));
    assert_ne!(chapter_content_hash(&p1), chapter_content_hash(&p3));
}

#[test]
fn parse_translations_json_happy_path() {
    let raw = r#"{"translations":[{"id":"a","text":"Hola"},{"id":"b","text":"Mundo"}]}"#;
    let ids = vec!["a".to_string(), "b".to_string()];
    let out = parse_translations_json(raw, &ids).unwrap();
    assert_eq!(out.len(), 2);
    assert_eq!(out[0].id, "a");
    assert_eq!(out[0].translated_text, "Hola");
    assert_eq!(out[1].translated_text, "Mundo");
}

#[test]
fn parse_translations_json_accepts_wrapped_text() {
    let raw =
        "Here is the result:\n```json\n{\"translations\":[{\"id\":\"x\",\"text\":\"Uno\"}]}\n```";
    let ids = vec!["x".to_string()];
    let out = parse_translations_json(raw, &ids).unwrap();
    assert_eq!(out[0].translated_text, "Uno");
}

#[test]
fn parse_translations_json_reorders_to_expected() {
    let raw = r#"{"translations":[{"id":"b","text":"Dos"},{"id":"a","text":"Uno"}]}"#;
    let ids = vec!["a".to_string(), "b".to_string()];
    let out = parse_translations_json(raw, &ids).unwrap();
    assert_eq!(out[0].id, "a");
    assert_eq!(out[0].translated_text, "Uno");
    assert_eq!(out[1].id, "b");
}

#[test]
fn parse_translations_json_fails_on_missing_id() {
    let raw = r#"{"translations":[{"id":"a","text":"Uno"}]}"#;
    let ids = vec!["a".to_string(), "b".to_string()];
    let err = parse_translations_json(raw, &ids).unwrap_err();
    match err {
        ProviderError::InvalidResponse(msg) => assert!(msg.contains("Missing translations")),
        other => panic!("unexpected error: {other:?}"),
    }
}

#[test]
fn parse_translations_json_fails_on_unknown_id() {
    let raw = r#"{"translations":[{"id":"a","text":"Uno"},{"id":"z","text":"??"}]}"#;
    let ids = vec!["a".to_string()];
    let err = parse_translations_json(raw, &ids).unwrap_err();
    match err {
        ProviderError::InvalidResponse(msg) => assert!(msg.contains("Unknown ids")),
        other => panic!("unexpected error: {other:?}"),
    }
}

#[test]
fn prompt_contains_rules_and_glossary() {
    let system = prompts::build_system_prompt();
    assert!(system.contains("traductor literario"));
    assert!(system.contains("JSON"));
    assert!(system.contains("honoríficos"));

    let glossary = vec![yomitranslate_server::glossary::GlossaryEntry {
        id: uuid::Uuid::new_v4(),
        novel_id: uuid::Uuid::new_v4(),
        source_term: "勇者".to_string(),
        translated_term: "Héroe".to_string(),
        description: Some("Protagonista".to_string()),
        category: Some("personaje".to_string()),
        created_at: chrono::Utc::now(),
        updated_at: chrono::Utc::now(),
    }];
    let user = prompts::build_user_prompt("ja", "es", &glossary, &[("p1".into(), "テスト".into())]);
    assert!(user.contains("勇者 => Héroe"));
    assert!(user.contains("Protagonista"));
    assert!(user.contains("p1"));
    assert!(user.contains("テスト"));
}

#[test]
fn mock_provider_translates() {
    let rt = tokio::runtime::Runtime::new().unwrap();
    rt.block_on(async {
        use yomitranslate_server::providers::{MockProvider, TranslationProvider};
        let p = MockProvider::new();
        let req = TranslationRequest {
            source_language: "ja".to_string(),
            target_language: "es".to_string(),
            system_prompt: "sys".to_string(),
            user_prompt: "usr".to_string(),
            items: vec![
                TranslationItem {
                    id: "1".into(),
                    source_text: "こんにちは".into(),
                },
                TranslationItem {
                    id: "2".into(),
                    source_text: "世界".into(),
                },
            ],
        };
        let out = p.translate(req).await.unwrap();
        assert_eq!(out.len(), 2);
        assert_eq!(out[0].id, "1");
        assert!(out[0].translated_text.contains("こんにちは"));
    });
}
