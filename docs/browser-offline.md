# YTB-08 · Descargas y lectura sin conexión

Versión `0.9.0-alpha.1+11` (comparte versión con YTB-09). Solo afecta a la aplicación Android: no cambia el backend Rust, PostgreSQL, el userscript ni la API pública. Reutiliza la autenticación, el cliente HTTP, SQLite, el lector, las preferencias y el historial existentes.

## Uso

1. Abre **⋮ → Biblioteca e historial** y entra en la pestaña **Descargas**.
2. Pulsa **Descargar del servidor** y elige una novela registrada en el backend (solo se listan las de `target_language = es`). Se guarda su índice de capítulos.
3. En la lista de capítulos selecciona con las casillas, con **Rango** (`1-3,5,8`) o con **Todos / ninguno**.
4. Pulsa **Descargar** para obtener los capítulos que falten o **Actualizar** para volver a consultar los seleccionados.
   - Los duplicados ya descargados no se vuelven a pedir en una descarga normal.
   - El progreso y el botón **Detener** aparecen durante la operación.
   - Un fallo se informa sin borrar lo ya guardado; se puede reanudar descargando de nuevo.
5. Toca un capítulo para leerlo. Si existe copia local se usa siempre esa copia; si falta y hay conexión se intenta obtener del servidor. En el lector, **Anterior** y **Siguiente** recorren el índice del libro.
6. La cabecera de la novela y la pestaña Descargas muestran cuántos capítulos están descargados y su tamaño de texto en KiB.
7. El icono de papelera elimina un capítulo o la novela completa, siempre con confirmación.

**«Descargar del servidor» incluye únicamente los capítulos registrados en el backend.** Los capítulos que existan en Kakuyomu pero todavía no se hayan sincronizado no aparecen y no forman parte de la descarga completa. La novela puede seguir abriéndose en el navegador para sincronizarlos.

## Instantáneas y validación

Cada capítulo se guarda como una instantánea completa de la API, no como texto extraído del WebView:

- `GET /chapters/:id` y `GET /chapters/:id/translations?target_language=es` se piden con el `ApiClient` existente (HTTPS validado, token de la sesión, timeouts y sin redirecciones).
- Antes de escribir nada en SQLite se valida: UUID de novela, capítulo y párrafos; `novel_id`/`chapter_id` coherentes; idioma `es`; conteos de párrafos; ordinales estrictamente crecientes (pueden empezar en 0); UUID de párrafo únicos; textos originales no vacíos; traducciones nulas o no vacías; coherencia de `cached`; `source_hash` SHA-256 de cada original y `content_hash` del capítulo calculado como SHA-256 de `ordinal + "\n" + source_text + "\n---\n"` en orden, igual que el servidor.
- La escritura es una transacción SQLite y exige que el catálogo de la novela exista. Si falla la validación, la red o la transacción, no se guarda una instantánea parcial y se conserva la copia anterior.
- Se admite guardar una primera copia con párrafos sin traducir; el lector muestra el aviso correspondiente y la exportación se detiene. Una actualización incompleta **nunca sustituye** una copia local completa: se rechaza y se conserva la anterior.
- **Actualizar** solo reemplaza si cambiaron `content_hash` o `updated_at`; si no, reutiliza la copia local. Si la respuesta remota es inválida o falla, la copia válida permanece.

## Sincronización y cambios

- La conectividad se obtiene de Android mediante un `EventChannel` nativo (`ConnectivityManager.NetworkCallback` y `NET_CAPABILITY_VALIDATED`), sin añadir dependencias de Flutter. Indica red validada por Android, no que el backend esté disponible.
- Al recuperar red, para el servidor configurado actualmente se consultan solo los metadatos de los capítulos descargados de cada novela. Si el `content_hash` remoto difiere del guardado, el capítulo muestra **Actualización disponible**.
- La reconexión no descarga ni sustituye textos: la actualización requiere pulsar **Actualizar** o abrir el capítulo para pedirlo. El aviso desaparece cuando el capítulo se actualiza, se elimina o vuelve a coincidir. Un error en una novela no impide comprobar las demás.
- Al refrescar el catálogo se conservan los capítulos descargados aunque ya no aparezcan en el servidor, para no perder contenido local; siguen visibles y legibles hasta borrarlos.

## Lector sin conexión

`OfflineReader` implementa el mismo contrato `ReadingSource` que el lector existente, por lo que se reutilizan `ReaderScreen`, los ajustes de modo/tamaño y la biblioteca/historial:

- El original se decodifica con `normalize: false` para conservar exactamente espacios y saltos del snapshot.
- Los ordinales remotos se adaptan solo en memoria al ordinal visual 1..N; en SQLite se conservan los ordinales originales.
- No realiza ninguna petición de red. Si faltan traducciones en una instantánea guardada, el lector lo avisa.
- Leer no modifica ni elimina la descarga.

## Arquitectura

| Componente | Responsabilidad |
| --- | --- |
| `OfflineBook` / `OfflineChapter` | Instantánea serializable y validación estricta de la respuesta API. |
| `OfflineStorage` | Contrato de persistencia, implementado por `SqfliteSessionStorage`. |
| `OfflineController` | Catálogo remoto, descargas secuenciales, cancelación, actualización, borrado, cambios y reconexión. |
| `Downloads` / `DownloadChapters` | Pestaña Descargas, selección, rango, progreso, estado, apertura del lector y exportación. |
| `OfflineReader` | Adaptador de solo lectura para el lector nativo. |
| `AndroidNetwork` + `MainActivity` | Avisos de conectividad validada de Android. |
| `ReaderScreen` / `ReadingSource` | Lector compartido; se añade el pie opcional Anterior/Siguiente. |

`OfflineController` vive en `TabsController`, igual que `ReaderPreferences` y `LibraryController`. La pestaña **Descargas** se añade a `LibraryScreen` solo cuando el almacenamiento implementa `OfflineStorage`.

## SQLite

El esquema pasa de v5 a v6. La migración es aditiva: crea las tablas nuevas sin tocar pestañas, configuración, token, preferencias del lector, biblioteca ni historial. No hay migración inversa.

- `offline_catalog(base, novel_id, novel, chapters)`: índice por novela; `novel` y `chapters` son JSON. La clave primaria es `(base, novel_id)`.
- `offline_content(base, chapter_id, novel_id, chapter, data, downloaded, bytes)`: instantánea completa por capítulo. La clave primaria es `(base, chapter_id)`.

`base` es la URL base de la API, de modo que dos servidores con los mismos UUID remotos quedan aislados. Al actualizar el catálogo no se guardan en él campos derivados (`downloaded`, `offline_bytes`, `content_hash`); se calculan al leer las descargas. El tamaño mostrado es el de `data` serializado en UTF-8, no el espacio físico exacto de SQLite. No se guarda el token en estas tablas.

Borrar una descarga solo elimina filas de `offline_content` (y la cabecera de catálogo si se borra la novela completa); no toca `library_novel` ni `reading_history`.

## Pruebas y validación real

- `flutter analyze`: sin incidencias.
- `flutter test`: **140 correctas** el 31/12/2026. Las 28 pruebas nuevas están en `offline_test.dart` (11) y `export_test.dart` (17); las de YTB-08 usan SQLite real con `sqflite_common_ffi`, servidor simulado y dobles de widgets. Cubren descarga, duplicados, persistencia, lectura bilingüe sin red, error, cancelación, reanudación, validación/hash, rollback, actualización incompleta, borrado aislado, servidor distinto, reconexión, actualización de catálogo, migración v5→v6, lector con navegación, confirmación de borrado, aviso de actualización y falta de capítulos locales al exportar.
- **Comprobación real en Android (31/12/2026)**: se instaló el APK de depuración con `adb install -r` sobre `0.7.2-alpha.1+9` en un `24116RACCG` (Android 17), sin desinstalar ni borrar datos. Se comprobó que se conservaron pestañas, sesión, biblioteca e historial, y que Biblioteca mostraba las tres pestañas.
  - **Descarga real**: «Descargar del servidor» listó las novelas del servidor configurado; al abrir una novela se cargó un índice de 6 capítulos registrados. Se descargaron dos capítulos (194,1 KiB en total), que quedaron como **Disponible offline** y con contador 2/6.
  - **Sin conexión tras reinicio**: se activó el modo avión, se forzó el cierre y se reabrió la app. Sin red, la pestaña Descargas conservó los 2 capítulos y el lector mostró «JA → ES · Offline · 138/138» y «153/153» en los dos capítulos, con **Siguiente** y **Anterior** funcionando y el modo **Bilingüe** mostrando japonés y español. El navegador mostró el error de red esperado.
  - **Borrado**: el diálogo de confirmación apareció y, al confirmar, las descargas quedaron vacías; se conservaron la biblioteca y el historial. Después se borraron del dispositivo los archivos de prueba y se desactivó el modo avión.
- Quedan pendientes de comprobar en dispositivo real: el aviso **Actualización disponible** tras modificar un capítulo en el servidor (se evitó alterar datos del servidor), la cancelación con red lenta, el comportamiento con almacenamiento lleno, rotación/tema y sesiones muy largas.

## Limitaciones

- Solo Android y solo novelas/capítulos registrados en el backend; no hay descarga desde la página de Kakuyomu ni sincronización en segundo plano.
- No hay cuota de almacenamiento propia ni descarga en streaming: cada capítulo se mantiene en memoria durante la petición y la escritura.
- La reconexión solo comprueba el servidor configurado en ese momento y no garantiza que el backend esté disponible.
- «Completa» significa todos los capítulos registrados en el backend, no todos los publicados en Kakuyomu.
- Sin transferencia entre dispositivos, copia de seguridad ni migración inversa de SQLite.
- La comprobación real en Android es parcial: cubre descarga, lectura sin conexión, navegación, modo bilingüe y borrado, no los puntos pendientes indicados arriba.
