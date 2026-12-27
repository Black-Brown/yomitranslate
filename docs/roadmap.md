# Roadmap

Versionado: SemVer. Objetivo inicial: `0.1.0-alpha.1`.

## 0.1.0-alpha.1 — Infraestructura, PostgreSQL y persistencia (actual)
- [x] Workspace Rust + Axum.
- [x] Docker Compose con PostgreSQL 16.
- [x] Migraciones SQLx (novels/chapters/paragraphs/translations/glossary).
- [x] Repositorios y validaciones básicas.
- [x] Configuración por `.env` y logging.
- [x] Pruebas unitarias de lógica núcleo; integración DB preparada (ignored sin DB).

## 0.2.0-alpha.1 — Motor de traducción y proveedores
- [x] Trait `TranslationProvider`.
- [x] Proveedor Ollama (configurable, chequeo de estado).
- [x] Proveedor DeepSeek (API key solo backend).
- [x] Caché persistente en PostgreSQL.
- [x] Batching y validación de respuestas JSON.
- [ ] Reintentos con backoff para errores transitorios seguros.
- [ ] Métricas básicas de traducción (latencia, tokens si disponibles).

## 0.3.0-alpha.1 — Userscript bilingüe
- [x] Detección de párrafos japoneses.
- [x] Renderizado JP arriba / ES abajo (sin reemplazar original).
- [x] Panel flotante, estado, toggle, configuración.
- [x] MutationObserver para contenido dinámico.
- [x] Adaptador genérico.
- [ ] Pruebas automatizadas de DOM/userscript (ej. Playwright/jsdom).

## 0.4.0-beta.1 — Automatización y adaptadores
- [ ] Adaptadores específicos por sitios comunes.
- [ ] Auto-traducción por cambio de capítulo más robusta (SPA).
- [ ] Reanudación de lotes grandes con progreso.
- [ ] CLI/utilidad para importar/exportar glosarios.

## 0.5.0-beta.1 — Glosarios y contexto literario
- [ ] UI de glosario en userscript.
- [ ] Resumen de capítulo previo como contexto.
- [ ] Memoria de estilo por novela.
- [ ] Revisión manual de traducciones.

## 1.0.0 — Estable
Criterios mínimos:
- Instalación reproducible documentada.
- Tests unitarios + integración DB en CI/entorno reproducible.
- Manejo robusto de errores/rate limits.
- Adaptadores validados en sitios objetivo.
- Sin pérdidas de contenido ni corrupciones de caché.
- Seguridad básica verificada (sin fuga de API keys).