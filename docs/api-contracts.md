# Contratos API (v1)

Base URL: `http://127.0.0.1:3000/api/v1`
Formato: JSON (`Content-Type: application/json`)

## Errores

Formato consistente:

```json
{
  "error": {
    "code": "validation_error",
    "message": "title is required",
    "request_id": "uuid"
  }
}
```

Códigos usados: `bad_request`, `validation_error`, `not_found`, `conflict`, `provider_error`, `database_error`, `migration_error`, `internal_error`.

## Health / Estado

### `GET /health`
Respuesta `200`:
```json
{ "status": "ok", "service": "yomitranslate-server", "version": "0.1.0-alpha.1" }
```

### `GET /providers/status`
Respuesta `200`:
```json
{
  "provider": "ollama",
  "model": "qwen3:4b",
  "available": true,
  "message": "Ollama is reachable and the configured model is available."
}
```

## Novelas

### `POST /novels`
Request:
```json
{
  "title": "Nombre de la novela",
  "source_url": "https://sitio/novela",
  "source_language": "ja",
  "target_language": "es"
}
```
Notas:
- `source_language` default `ja`, `target_language` default `es`.
- Upsert por `(source_url, target_language)` (si existe, actualiza metadatos).

Respuesta `201` (o `200` en upsert): objeto `Novel`.

### `GET /novels`
Lista novelas.

### `GET /novels/:id`
Obtiene una novela.

## Capítulos

### `POST /novels/:id/chapters`
Request:
```json
{
  "chapter_number": 1,
  "title": "第1話 始まり",
  "source_url": "https://sitio/novela/cap-1",
  "paragraphs": [
    { "ordinal": 0, "source_text": "日本語の文章..." },
    { "ordinal": 1, "source_text": "次の文章..." }
  ]
}
```
Comportamiento:
- Upsert por `(novel_id, source_url)`.
- Si cambia `content_hash`, se reemplazan párrafos del capítulo (y se invalidan traducciones antiguas por cascade al borrar párrafos).
- Si no cambia, conserva párrafos/traducciones existentes.

Respuesta `201` (nuevo) / `200` (existente):
```json
{
  "chapter": { "...": "ChapterResponse", "paragraph_count": 120 },
  "was_created": true,
  "content_changed": true
}
```

### `GET /novels/:id/chapters`
Lista capítulos de la novela.

### `GET /chapters/:id`
Detalle de capítulo (incluye `paragraph_count`).

## Traducciones

### `GET /chapters/:id/translations?target_language=es&prompt_version=v1`
Devuelve el estado de traducción por párrafo (en orden).
Respuesta `200`:
```json
{
  "chapter_id": "uuid",
  "novel_id": "uuid",
  "target_language": "es",
  "prompt_version": "v1",
  "total_paragraphs": 2,
  "translated_paragraphs": 1,
  "items": [
    {
      "paragraph_id": "uuid",
      "ordinal": 0,
      "source_text": "...",
      "source_hash": "...",
      "translated_text": "...",
      "provider": "ollama",
      "model": "qwen3:4b",
      "prompt_version": "v1",
      "cached": true
    }
  ]
}
```

### `POST /translations`
Request:
```json
{
  "chapter_id": "uuid",
  "paragraph_ids": ["uuid-opcional"],
  "target_language": "es",
  "prompt_version": "v1",
  "force": false
}
```
Notas:
- Si `paragraph_ids` se omite, traduce los párrafos pendientes del capítulo.
- `force=true` fuerza retraducción aunque exista caché.
- El backend procesa en lotes según `TRANSLATION_MAX_BATCH_SIZE`.

Respuesta `200`:
```json
{
  "chapter_id": "uuid",
  "novel_id": "uuid",
  "target_language": "es",
  "prompt_version": "v1",
  "provider": "ollama",
  "model": "qwen3:4b",
  "total_requested": 20,
  "translated_now": 15,
  "reused_from_cache": 5,
  "items": [/* TranslationItemResponse */]
}
```

## Glosario

### `GET /novels/:id/glossary`
Lista entradas del glosario.

### `POST /novels/:id/glossary`
Request:
```json
{
  "source_term": "勇者",
  "translated_term": "Héroe",
  "description": "Protagonista",
  "category": "personaje"
}
```
Upsert por `(novel_id, source_term)`.

## Validaciones / límites

- `source_url` y `title` con longitud máxima.
- Párrafos: no vacíos, ordinales únicos, máximo por capítulo.
- `TRANSLATION_MAX_TEXT_CHARS` limita tamaño por párrafo enviado al proveedor.
- `TRANSLATION_MAX_BATCH_SIZE` limita lote al proveedor.
- `TRANSLATION_MAX_REQUEST_BODY_BYTES` limita body HTTP.