# Despliegue en Render (Docker)

Esta guía prepara YomiTranslate para un despliegue **personal/privado** en Render usando Docker.

## 1. Requisitos
- Repo en GitHub con este proyecto.
- Render Web Service (Docker).
- PostgreSQL en Render (managed) o externo.
- Clave de proveedor de traducción (ej. Token Harbor / DeepSeek-compatible) si usarás `deepseek`.

> No subas `.env` ni claves al repo. Configura secretos en Render.

## 2. Crear PostgreSQL
1. En Render crea un PostgreSQL.
2. Copia la `Internal Database URL` (o External si aplica) y úsala como `DATABASE_URL`.
3. Verifica que la DB acepte conexiones desde el servicio.

Las migraciones SQLx se ejecutan automáticamente al iniciar el backend (`sqlx::migrate!`).

## 3. Crear Web Service (Docker)
1. Render -> New -> Web Service -> conecta el repo.
2. Environment: **Docker**.
3. Render detectará el `Dockerfile` en la raíz.
4. Región/plan según necesidad (personal).

## 4. Variables de entorno (Render)
Configura al menos:

- `SERVER_HOST=0.0.0.0`
- `PORT` (Render la inyecta automáticamente; no hace falta fijarla)
- `DATABASE_URL=postgres://...` (Render Postgres)
- `TRANSLATION_PROVIDER=deepseek` (o `ollama`/`mock`)
- `DEEPSEEK_BASE_URL=https://tokenharbor.ai/v1` (si usas Token Harbor)
- `DEEPSEEK_API_KEY=...` (secreto)
- `DEEPSEEK_MODEL=deepseek-v4.1-flash:free` (o el modelo habilitado)
- `CORS_ALLOWED_ORIGINS=https://tu-origen.example` (dominios desde donde se usará el userscript/web; para uso personal, incluye solo los necesarios)
- `API_ACCESS_TOKEN=...` (token estático fuerte para despliegue privado)
- `RUST_LOG=info,yomitranslate_server=info,sqlx=warn`
- `TRANSLATION_TIMEOUT_SECS=300`
- `TRANSLATION_MAX_BATCH_SIZE=5`

Notas:
- `DEEPSEEK_BASE_URL/KEY/MODEL` también sirven para gateways OpenAI-compatible.
- Si `API_ACCESS_TOKEN` está vacío/no definido, la API queda sin auth (solo recomendado en local).
- `/api/v1/health` queda público para health checks.

## 5. Seguridad (despliegue personal privado)
- Usa `API_ACCESS_TOKEN` largo y aleatorio.
- Configura `CORS_ALLOWED_ORIGINS` estricto (no uses `*`).
- No expongas la API key del proveedor en el userscript.
- La app no tiene multiusuario/rate-limit global; manten la URL privada.
- Revisa logs de Render: no deben contener tokens/API keys.

## 6. Health check
- Path: `/api/v1/health`
- Respuesta esperada: JSON con `status:"ok"`

El `Dockerfile` también define `HEALTHCHECK` local.

## 7. Verificación post-deploy
1. `GET https://<tu-servicio>/api/v1/health` -> 200.
2. `GET /api/v1/providers/status` con `Authorization: Bearer <API_ACCESS_TOKEN>`.
3. Desde Tampermonkey configura:
   - `API URL` = `https://<tu-servicio>/api/v1`
   - `API token` = el mismo `API_ACCESS_TOKEN`
4. Probar "Probar conexión" y luego "Traducir capítulo".

## 8. Actualización
- Push a la rama desplegada en Render.
- Render reconstruye la imagen Docker.
- Al arrancar se aplican migraciones pendientes automáticamente.

## 9. Backups / consideraciones
- Usa backups automáticos de Render Postgres.
- Las traducciones/glosarios quedan en PostgreSQL (volumen gestionado por Render).
- Antes de cambios de esquema complejos, respalda la DB.
- Si cambias de proveedor/modelo, la caché se separa por proveedor+modelo (no se reutiliza incorrectamente).
