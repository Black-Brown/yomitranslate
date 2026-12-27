# Base de datos

PostgreSQL 16+ con migraciones SQLx (`migrations/`).

## Tablas

### `novels`
- `id` UUID PK (default `gen_random_uuid()`)
- `title` TEXT NOT NULL
- `source_url` TEXT NOT NULL
- `source_language` TEXT NOT NULL DEFAULT `ja`
- `target_language` TEXT NOT NULL DEFAULT `es`
- `created_at` TIMESTAMPTZ NOT NULL DEFAULT NOW()
- `updated_at` TIMESTAMPTZ NOT NULL DEFAULT NOW()

Constraints:
- `UNIQUE (source_url, target_language)`

### `chapters`
- `id` UUID PK
- `novel_id` UUID NOT NULL FK → `novels(id)` ON DELETE CASCADE
- `chapter_number` INTEGER NULL
- `title` TEXT NULL
- `source_url` TEXT NOT NULL
- `content_hash` TEXT NOT NULL (SHA-256 del contenido ordenado)
- `created_at` / `updated_at` TIMESTAMPTZ

Constraints:
- `UNIQUE (novel_id, source_url)`

Índices:
- `idx_chapters_novel_id (novel_id)`
- `idx_chapters_novel_number (novel_id, chapter_number)`

### `paragraphs`
- `id` UUID PK
- `chapter_id` UUID NOT NULL FK → `chapters(id)` ON DELETE CASCADE
- `ordinal` INTEGER NOT NULL
- `source_text` TEXT NOT NULL
- `content_hash` TEXT NOT NULL (SHA-256 del texto)
- `created_at` TIMESTAMPTZ

Constraints:
- `UNIQUE (chapter_id, ordinal)` (la identidad del párrafo es su posición)
- `CHECK (ordinal >= 0)`

Nota: **no** se fuerza unicidad por `content_hash` dentro del capítulo. Un capítulo puede contener texto repetido legítimamente (separadores, onomatopeyas, refranes, etc.). El `content_hash` se conserva para trazabilidad.

Índices:
- `idx_paragraphs_chapter_id (chapter_id)`
- `idx_paragraphs_hash (content_hash)`

### `translations`
- `id` UUID PK
- `paragraph_id` UUID NOT NULL FK → `paragraphs(id)` ON DELETE CASCADE
- `target_language` TEXT NOT NULL DEFAULT `es`
- `translated_text` TEXT NOT NULL
- `provider` TEXT NOT NULL
- `model` TEXT NOT NULL
- `prompt_version` TEXT NOT NULL
- `created_at` / `updated_at` TIMESTAMPTZ

Constraints:
- `UNIQUE (paragraph_id, target_language, prompt_version, provider, model)` (caché persistente / idempotencia)

Índices:
- `idx_translations_paragraph_id`
- `idx_translations_lookup (paragraph_id, target_language, prompt_version, provider, model)`

Nota: la caché distingue **provider+model** para evitar reutilizar una traducción cuando se cambia de proveedor/modelo.

### `glossary_entries`
- `id` UUID PK
- `novel_id` UUID NOT NULL FK → `novels(id)` ON DELETE CASCADE
- `source_term` TEXT NOT NULL
- `translated_term` TEXT NOT NULL
- `description` TEXT NULL
- `category` TEXT NULL
- `created_at` / `updated_at` TIMESTAMPTZ

Constraints:
- `UNIQUE (novel_id, source_term)`

Índices:
- `idx_glossary_novel_id (novel_id)`

## Reglas de integridad

- FKs con `ON DELETE CASCADE` para mantener coherencia al borrar novela/capítulo.
- `updated_at` se actualiza por trigger (`set_updated_at()`).
- Orden de párrafos garantizado por `ordinal` + UNIQUE.
- Hash SHA-256:
  - capítulo: hash del contenido ordenado (`ordinal + texto`) para detectar cambios.
  - párrafo: hash del texto fuente.
- No se guardan múltiples traducciones para la misma combinación `(paragraph_id, target_language, prompt_version)`.

## Caché persistente

La caché se implementa con la tabla `translations`. El servicio:
1. consulta traducciones existentes para el capítulo/idioma/prompt_version,
2. envía al proveedor solo párrafos pendientes,
3. hace `UPSERT` al guardar.

## Operación

Levantar DB local:

```powershell
docker compose up -d
```

Aplicación de migraciones: automática al iniciar el servidor (`sqlx::migrate!`).

Migración manual (opcional, si se usa `sqlx-cli`):

```powershell
sqlx migrate run --database-url $env:DATABASE_URL
```