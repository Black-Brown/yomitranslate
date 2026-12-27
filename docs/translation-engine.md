# Motor de traducción

## Objetivo

Traducir párrafos de novelas japonesas al español con consistencia literaria, usando caché persistente y proveedores intercambiables.

## Contrato de proveedor

`TranslationProvider` (`apps/server/src/providers/mod.rs`):

- `name() -> &str`
- `model() -> &str`
- `translate(request) -> Result<Vec<TranslatedItem>, ProviderError>`
- `status() -> ProviderStatus`

Implementaciones:
- `OllamaProvider` (`ollama.rs`): llama a `POST /api/chat` de Ollama.
- `DeepSeekProvider` (`deepseek.rs`): llama a `POST /chat/completions` compatible con DeepSeek.
- `MockProvider` (`mock.rs`): para pruebas/desarrollo sin IA externa.

## Prompting

Versión actual: `PROMPT_VERSION = "v1"` (`apps/server/src/prompts/mod.rs`).

Reglas incluidas:
- traducción literaria JA→ES natural;
- conservar significado y matiz;
- conservar honoríficos japoneses cuando aportan matiz;
- mantener nombres/términos consistentes;
- no inventar ni añadir explicaciones;
- salida JSON estricta.

Formato de salida exigido:

```json
{
  "translations": [
    {"id": "<paragraph_uuid>", "text": "<traducción>"}
  ]
}
```

El parser acepta pequeñas variaciones (`text`/`translated_text`/`translation`) y extrae el objeto JSON si viene envuelto en texto, pero valida:
- JSON válido,
- IDs esperados completos,
- sin IDs desconocidos,
- reordenamiento al orden original.

## Glosario

Antes de traducir, el servicio carga el glosario de la novela y lo inserta en el prompt como reglas de terminología (`source_term => translated_term`).

## Caché y batching

Servicio: `apps/server/src/translation/service.rs`.

1. Obtiene capítulo, novela y párrafos.
2. Consulta traducciones existentes (`paragraph_id + target_language + prompt_version`).
3. Reutiliza caché (salvo `force=true`).
4. Re-chequea caché por párrafo justo antes de enviar (mitiga carreras).
5. Envía solo pendientes al proveedor en lotes (`TRANSLATION_MAX_BATCH_SIZE`).
6. Valida respuesta y hace `UPSERT` en `translations`.
7. Devuelve resultado completo del capítulo/scope.

## Manejo de errores

- Timeout/conexión/modelo no disponible: error de proveedor con mensaje claro.
- Respuesta incompleta/JSON inválido/IDs faltantes: `ProviderError::InvalidResponse`.
- Errores se mapean a `502 provider_error` (o validación/config según caso).
- No se registran API keys ni contenido sensible en logs.

## Límites

- `TRANSLATION_TIMEOUT_SECS`
- `TRANSLATION_MAX_BATCH_SIZE`
- `TRANSLATION_MAX_TEXT_CHARS`
- `TRANSLATION_MAX_REQUEST_BODY_BYTES`

## Futuro (no implementado)

- Resúmenes de capítulo como contexto adicional.
- Reintentos con backoff por error transitorio (hoy se privilegia idempotencia/caché).
- Selección dinámica de proveedor por novela.
- Post-procesado de calidad (QA checks).