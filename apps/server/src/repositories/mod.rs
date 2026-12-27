pub mod chapters;
pub mod glossary;
pub mod novels;
pub mod translations;

use sha2::{Digest, Sha256};

pub fn sha256_hex(input: &str) -> String {
    let mut hasher = Sha256::new();
    hasher.update(input.as_bytes());
    hex::encode(hasher.finalize())
}

/// Hash chapter content based on ordered paragraph source texts.
/// This changes when any paragraph text or order changes.
pub fn chapter_content_hash(paragraphs: &[(i32, String)]) -> String {
    let mut hasher = Sha256::new();
    for (ordinal, text) in paragraphs {
        hasher.update(ordinal.to_string().as_bytes());
        hasher.update(b"\n");
        hasher.update(text.as_bytes());
        hasher.update(b"\n---\n");
    }
    hex::encode(hasher.finalize())
}
