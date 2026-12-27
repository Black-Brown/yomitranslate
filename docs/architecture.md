# Arquitectura

## Resumen

YomiTranslate es un **monolito modular** en Rust con una interfaz de lectura entregada como **userscript** (Tampermonkey). La persistencia es PostgreSQL. Los proveedores de IA se abstraen detrás de un trait común.

```
Tampermonkey Userscript (JS)
        |
        | HTTP (JSON) /api/v1
        v
Axum Server (Rust)
  |- API layer (DTOs/validación)
  |- Translation service (orquestación, caché, batching)
  |- Provider layer (Ollama / DeepSeek / mock)
  |- Repositories (SQLx)
        |
        v
PostgreSQL (novels, chapters, paragraphs, translations, glossary)
```

## Decisiones clave

- **Monolito modular**: simple de operar localmente, suficiente para MVP monousuario.
- **Rust + Axum + Tokio**: backend async, tipado fuerte, buen manejo de errores.
- **PostgreSQL + SQLx**: caché persistente y datos estructurados; migraciones versionadas.
- **Trait `TranslationProvider`**: desacopla negocio de proveedor; permite mock en tests y nuevos proveedores.
- **Userscript independiente**: no depende del bundling del backend; se instala directo en Tampermonkey.
- **Caché por párrafo**: se traduce solo lo pendiente (por `paragraph_id + target_language + prompt_version`).

## Módulos backend

- `config/`: carga/validación de variables de entorno.
- `api/`: handlers HTTP, DTOs de entrada/salida.
- `translation/`: orquestación de traducción, batch, reuso de caché.
- `providers/`: `ollama`, `deepseek`, `mock`, parsing/validación de respuesta JSON.
- `prompts/`: prompt de sistema/usuario versionado.
- `repositories/`: acceso a DB (novels/chapters/glossary/translations).
- `errors/`: errores tipados → respuestas JSON consistentes.
- `migrations/`: esquema SQL.

## Flujo de traducción

1. Userscript detecta párrafos JP y crea/actualiza novela+capítulo (`POST /novels`, `POST /novels/:id/chapters`).
2. Userscript solicita traducción (`POST /translations` con `chapter_id`).
3. Backend carga párrafos + traducciones existentes.
4. Filtra pendientes (o fuerza retraducción si se pide).
5. Construye prompt (reglas literarias + glosario + párrafos con IDs).
6. Llama al proveedor en lotes.
7. Valida JSON de respuesta (IDs completos, sin extras).
8. Persiste traducciones (`UPSERT` por párrafo/idioma/prompt_version).
9. Devuelve estado por párrafo (traducido/caché).

## Concurrencia y deduplicación

- Restricción única en `translations(paragraph_id, target_language, prompt_version)`.
- Antes de llamar al proveedor se re-chequea caché por párrafo (reduce duplicados en carreras).
- `UPSERT` para idempotencia en persistencia.
- No se implementa locking distribuido (innecesario en MVP monousuario).

## Userscript

- Adaptador genérico (`GenericAdapter`) detecta contenedor principal y párrafos.
- Filtra elementos no-contenido (nav/header/footer/aside/roles/UI).
- Inserta nodo de traducción debajo del párrafo original (no reemplaza).
- `MutationObserver` para contenido dinámico/cambios de página.
- Panel flotante: traducir, mostrar/ocultar, estado proveedor, config API.

## Extensibilidad prevista

- Más adaptadores por sitio (registrados antes del genérico).
- Nuevos proveedores implementando `TranslationProvider`.
- Contexto por resumen de capítulo (estructura preparada; no implementado).
- Autenticación multiusuario (fuera de MVP).