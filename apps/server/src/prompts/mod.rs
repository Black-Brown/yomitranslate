use crate::glossary::GlossaryEntry;

pub const PROMPT_VERSION: &str = "v1";

/// Builds the system prompt for Japanese->Spanish literary translation.
pub fn build_system_prompt() -> String {
    [
        "Eres un traductor literario profesional especializado en novelas japonesas al español.",
        "Tu tarea es traducir con naturalidad, precisión y coherencia narrativa.",
        "",
        "Reglas obligatorias:",
        "- Traduce del japonés al español neutro, con tono literario natural.",
        "- Conserva el significado, el matiz emocional y la intención de cada párrafo.",
        "- Mantén la coherencia de nombres propios, apodos y términos recurrentes.",
        "- Conserva honoríficos japoneses cuando aporten matiz cultural o relacional (por ejemplo: -san, -sama, -kun, -chan, -sensei). No los inventes si no aparecen.",
        "- Respeta el registro de diálogos y la voz de los personajes.",
        "- No inventes información, no añadas explicaciones, notas ni comentarios.",
        "- No omitas contenido salvo errores evidentes de repetición en el original; en caso normal traduce todo.",
        "- Si una frase es ambigua, elige la interpretación más coherente con el contexto.",
        "- Usa español fluido; evita calcos rígidos y traducciones literales que suenen antinaturales.",
        "",
        "Formato de salida (estricto):",
        "- Devuelve ÚNICAMENTE un objeto JSON válido.",
        "- El objeto debe tener una clave \"translations\" con un arreglo.",
        "- Cada elemento del arreglo debe ser un objeto con: \"id\" (string, el mismo id recibido) y \"text\" (string, la traducción).",
        "- No incluyas texto fuera del JSON.",
        "- No incluyas el texto original.",
        "- No reordenes los elementos.",
    ]
    .join("\n")
}

/// Builds the user prompt containing glossary context and the paragraphs to translate.
pub fn build_user_prompt(
    source_language: &str,
    target_language: &str,
    glossary: &[GlossaryEntry],
    items: &[(String, String)], // (id, source_text)
) -> String {
    let mut out = String::new();
    out.push_str(&format!(
        "Idioma origen: {source_language}\nIdioma destino: {target_language}\n\n"
    ));

    if !glossary.is_empty() {
        out.push_str("Glosario obligatorio para esta novela (respeta estas traducciones):\n");
        for g in glossary {
            out.push_str(&format!("- {} => {}", g.source_term, g.translated_term));
            if let Some(cat) = &g.category
                && !cat.trim().is_empty()
            {
                out.push_str(&format!(" [categoría: {}]", cat));
            }
            if let Some(desc) = &g.description
                && !desc.trim().is_empty()
            {
                out.push_str(&format!(" ({})", desc));
            }
            out.push('\n');
        }
        out.push('\n');
    } else {
        out.push_str("Glosario: (sin entradas)\n\n");
    }

    out.push_str("Traduce los siguientes párrafos. Devuelve el JSON con el mismo número de elementos y los mismos ids.\n\n");
    out.push_str("Entrada:\n");
    // Provide as JSON for clarity.
    let payload: Vec<serde_json::Value> = items
        .iter()
        .map(|(id, text)| serde_json::json!({"id": id, "text": text}))
        .collect();
    out.push_str(&serde_json::to_string_pretty(&payload).unwrap_or_else(|_| "[]".to_string()));
    out
}
