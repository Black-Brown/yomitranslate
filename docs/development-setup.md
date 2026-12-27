# Setup de desarrollo

## 1. Prerrequisitos

- Rust estable + Cargo
- Docker Desktop / Docker Engine + Compose
- Node.js (opcional, para `node --check` del userscript)
- Navegador con Tampermonkey

Verificación rápida (PowerShell):

```powershell
rustc --version
cargo --version
docker --version
node --version
```

## 2. Configuración

```powershell
Copy-Item .env.example .env
```

Variables importantes:

- `DATABASE_URL`: conexión PostgreSQL.
- `TRANSLATION_PROVIDER`: `ollama` | `deepseek` | `mock`.
- `OLLAMA_BASE_URL` / `OLLAMA_MODEL`.
- `DEEPSEEK_API_KEY` / `DEEPSEEK_MODEL`.
- `CORS_ALLOWED_ORIGINS`: orígenes permitidos para llamar la API desde el navegador.

## 3. Base de datos

Levantar Postgres:

```powershell
docker compose up -d
```

Comprobar estado:

```powershell
docker compose ps
docker compose logs postgres --tail=50
```

La migración se ejecuta automáticamente al iniciar el servidor.

## 4. Ejecutar backend

```powershell
cargo run -p yomitranslate-server
```

Endpoints de verificación:

```powershell
curl http://127.0.0.1:3000/api/v1/health
curl http://127.0.0.1:3000/api/v1/providers/status
```

## 5. Probar con mock (sin IA externa)

En `.env`:

```env
TRANSLATION_PROVIDER=mock
```

Esto permite validar el flujo API/caché/UI sin Ollama ni DeepSeek.

## 6. Probar con Ollama

```bash
ollama pull qwen3:4b
ollama serve
```

`.env`:

```env
TRANSLATION_PROVIDER=ollama
OLLAMA_BASE_URL=http://localhost:11434
OLLAMA_MODEL=qwen3:4b
```

## 7. Probar con DeepSeek / Token Harbor (OpenAI-compatible)

### Opción A: DeepSeek oficial

`.env`:
```env
TRANSLATION_PROVIDER=deepseek
DEEPSEEK_BASE_URL=https://api.deepseek.com
DEEPSEEK_API_KEY=sk-...
DEEPSEEK_MODEL=deepseek-chat
```

### Opción B: Token Harbor (DeepSeek gratis)

Token Harbor expone una API OpenAI-compatible. El modelo gratis `deepseek-v4.1-flash:free` funciona con el provider `deepseek` existente (solo cambias base URL, key y model).

`.env`:
```env
TRANSLATION_PROVIDER=deepseek
DEEPSEEK_BASE_URL=https://tokenharbor.ai/v1
DEEPSEEK_API_KEY=thk_live_TU_KEY_AQUI
DEEPSEEK_MODEL=deepseek-v4.1-flash:free
```

Notas:
- Crea la API key en https://tokenharbor.ai/dashboard/api-keys
- Habilita la ruta `:free` en el dashboard antes de usarla.
- Límites free (según Token Harbor): 60 req/min y 1800 req/hora por cuenta (los modelos `:free` no cobran saldo).
- No pongas la key en el userscript.

## 8. Userscript

- Instalar Tampermonkey.
- Crear script nuevo y pegar `apps/userscript/yomitranslate.user.js`.
- Ajustar `@connect` si el backend no está en localhost/127.0.0.1.
- Abrir una página con texto japonés.
- Usar botón `訳`.

## 9. Calidad / pruebas

```powershell
cargo fmt --all
cargo check -p yomitranslate-server
cargo clippy -p yomitranslate-server --all-targets
cargo test -p yomitranslate-server
node --check apps/userscript/yomitranslate.user.js
```

Integración DB (requiere DB arriba):

```powershell
$env:TEST_DATABASE_URL="postgres://yomi:yomi@localhost:5432/yomitranslate"
cargo test -p yomitranslate-server --test db_integration -- --ignored
```

## 10. Troubleshooting

- **Docker no conecta**: iniciar Docker Desktop / daemon. `docker compose up -d` fallará si el engine no está activo.
- **Ollama no disponible**: confirmar `ollama serve` y `ollama pull <modelo>`.
- **CORS bloqueado**: agregar el origen de la web al `CORS_ALLOWED_ORIGINS`.
- **API key DeepSeek inválida**: revisar `DEEPSEEK_API_KEY` en `.env`.
- **Sin párrafos detectados**: el adaptador genérico puede necesitar un selector específico para ese sitio (ver `docs/architecture.md`).