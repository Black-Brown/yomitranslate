# YomiTranslate

YomiTranslate permite leer novelas web japonesas en español (JP → ES). Un servidor modular (Rust + Axum + PostgreSQL) traduce y guarda los resultados. Se usa desde un userscript de Tampermonkey o desde **YomiTranslate Browser**, una aplicación Android.

- **Texto original** arriba.
- **Traducción al español** debajo.
- El contenido original **no se reemplaza**.
- Traducciones por lotes, con caché persistente en PostgreSQL.
- Glosarios por novela.
- Proveedores de traducción desacoplados: **Ollama** (local) y **DeepSeek** (API).

> Estado: servidor y userscript `0.1.0-alpha.1` (MVP técnico); aplicación Android `0.9.0-alpha.1+11`. Se versionan por separado.

## Arquitectura

- `apps/server`: API REST + motor de traducción + persistencia (Rust/Axum/SQLx).
- `apps/userscript`: userscript Tampermonkey (JS) que detecta párrafos, llama a la API y renderiza traducciones.
- `apps/browser`: YomiTranslate Browser (Flutter/Android), navegador que traduce dentro de la página de Kakuyomu; ver [`docs/browser-client.md`](docs/browser-client.md).
- `migrations/`: migraciones SQLx (PostgreSQL).
- `docs/`: documentación técnica.

Ver detalles en [`docs/architecture.md`](docs/architecture.md).

## Requisitos

- Rust estable (probado con Rust 1.98)
- Docker + Docker Compose (para PostgreSQL local)
- Node.js (solo para chequeo sintáctico opcional del userscript)
- Tampermonkey (para instalar el userscript)
- Flutter 3.50.4, JDK 21 y Android SDK 36 (solo para compilar la aplicación Android)
- Opcional: [Ollama](https://ollama.com/) con un modelo instalado (ej. `qwen3:4b`)
- Opcional: API key de DeepSeek (solo si usas provider `deepseek`)

## Inicio rápido

### 1) Configurar entorno

```powershell
Copy-Item .env.example .env
# Edita .env si necesitas cambiar DB/proveedor/modelo
```

### 2) Levantar PostgreSQL

```powershell
docker compose up -d
```

La base queda disponible en `postgres://yomi:yomi@localhost:5432/yomitranslate`.

### 3) Ejecutar el servidor

```powershell
cargo run -p yomitranslate-server
```

El servidor:
- carga `.env`,
- conecta a PostgreSQL,
- ejecuta migraciones SQLx automáticamente,
- expone la API en `http://127.0.0.1:3000/api/v1`.

### 4) (Opcional) Preparar Ollama

```bash
ollama pull qwen3:4b
ollama serve
```

Variables relevantes en `.env`:

```env
TRANSLATION_PROVIDER=ollama
OLLAMA_BASE_URL=http://localhost:11434
OLLAMA_MODEL=qwen3:4b
```

Para DeepSeek oficial:

```env
TRANSLATION_PROVIDER=deepseek
DEEPSEEK_BASE_URL=https://api.deepseek.com
DEEPSEEK_API_KEY=tu_api_key
DEEPSEEK_MODEL=deepseek-chat
```

Para Token Harbor (gratis, OpenAI-compatible, usa el mismo provider `deepseek`):

```env
TRANSLATION_PROVIDER=deepseek
DEEPSEEK_BASE_URL=https://tokenharbor.ai/v1
DEEPSEEK_API_KEY=thk_live_TU_KEY
DEEPSEEK_MODEL=deepseek-v4.1-flash:free
```

> La API key **nunca** va en el userscript.

### 5) Instalar el userscript

1. Instala Tampermonkey en tu navegador.
2. Crea un script nuevo y pega el contenido de [`apps/userscript/yomitranslate.user.js`](apps/userscript/yomitranslate.user.js).
3. Guarda y abre una página con texto japonés.
4. Usa el botón flotante `訳` → **Traducir capítulo**.

Por defecto el userscript apunta a `http://127.0.0.1:3000/api/v1` (configurable desde el panel).

## YomiTranslate Browser (Android)

- Traduce episodios de Kakuyomu **en su página original**, por lotes y solo cuando lo pides.
- Modos bilingüe y solo español, con opción de ocultar, detener y reanudar.
- Pestañas persistentes, lector independiente, biblioteca de novelas e historial.
- Descarga de capítulos para leer sin conexión, con actualización y borrado controlados.
- Exportación local en EPUB, PDF, TXT y DOCX (solo japonés, solo traducción o bilingüe), con guardado y compartición nativos de Android.
- El token se guarda en el almacenamiento seguro de Android y nunca llega a la página.

```powershell
cd apps/browser
flutter pub get
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

En la aplicación, abre **⋮ → Servidor y conexión** para indicar la URL HTTPS del servidor y el token. Después abre un capítulo de Kakuyomu y pulsa **Traducir**.

## Endpoints principales (v1)

- `GET /api/v1/health`
- `GET /api/v1/providers/status`
- `GET /api/v1/novels`
- `POST /api/v1/novels`
- `GET /api/v1/novels/:id`
- `GET /api/v1/novels/:id/chapters`
- `POST /api/v1/novels/:id/chapters`
- `GET /api/v1/chapters/:id`
- `GET /api/v1/chapters/:id/translations`
- `POST /api/v1/translations`
- `GET /api/v1/novels/:id/glossary`
- `POST /api/v1/novels/:id/glossary`

Ver contratos en [`docs/api-contracts.md`](docs/api-contracts.md).

## Pruebas

```powershell
cargo fmt --all
cargo check -p yomitranslate-server
cargo clippy -p yomitranslate-server --all-targets
cargo test -p yomitranslate-server
node --check apps/userscript/yomitranslate.user.js
```

Aplicación Android, desde `apps/browser`:

```powershell
flutter analyze
flutter test
```

Pruebas de integración con DB (requieren PostgreSQL corriendo):

```powershell
$env:TEST_DATABASE_URL="postgres://yomi:yomi@localhost:5432/yomitranslate"
cargo test -p yomitranslate-server --test db_integration -- --ignored
```

## Notas de seguridad

- No exponer la API key de DeepSeek/Token Harbor al frontend/userscript.
- CORS restrictivo por `CORS_ALLOWED_ORIGINS` (ajustar para orígenes de lectura).
- Para despliegue personal privado, configura `API_ACCESS_TOKEN` (Bearer token estático). El userscript permite guardarlo localmente; no lo incrustes en el código.
- `/api/v1/health` queda público para healthchecks; el resto de `/api/v1/*` puede protegerse con token.
- Límite de tamaño de body y timeouts configurables.
- Sin multiusuario/auth en MVP (monousuario local).
- Si despliegas públicamente (Render), la API quedará accesible por Internet: mantén CORS estricto, no compartas la URL públicamente y usa un proveedor/modelo con límites/coste controlado. Para uso personal, preferir ejecución local.

## Documentación

- [Arquitectura](docs/architecture.md)
- [Base de datos](docs/database.md)
- [Contratos API](docs/api-contracts.md)
- [Motor de traducción](docs/translation-engine.md)
- [Setup de desarrollo](docs/development-setup.md)
- [Despliegue en Render](docs/deployment-render.md)
- [Roadmap](docs/roadmap.md)
- Aplicación Android: [cliente](docs/browser-client.md), [traducción en la página](docs/browser-inpage.md), [conexión y API](docs/browser-api.md), [extracción de Kakuyomu](docs/browser-kakuyomu.md), [lector](docs/browser-reader.md), [biblioteca](docs/browser-library.md), [descargas sin conexión](docs/browser-offline.md) y [exportación](docs/browser-export.md)

## Licencia

MIT (ver intención del proyecto; agregar archivo LICENSE si se desea).