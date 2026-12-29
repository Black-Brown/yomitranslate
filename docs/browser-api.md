# YTB-04 · API y traducción manual

## Configurar y usar

1. Abre **⋮ → Servidor y conexión**. Base inicial: `https://yomitranslate-api.onrender.com/api/v1`. El plazo es 90 segundos por petición, ajustable de 1 a 600 segundos.
2. Si el servidor exige autenticación, introduce únicamente el valor del token de acceso a la API en el campo oculto. No es la clave del proveedor. **Guardar y probar** persiste la configuración antes de probarla. Un campo vacío conserva el valor asociado a esa base. Para sustituirlo escribe uno nuevo; para quitarlo selecciona **Eliminar token de esta URL**.
3. `GET /health` es público. **Conectado** y **HTTP 401** pueden coexistir: el servidor responde pero deniega `GET /providers/status`. Se muestra proveedor, modelo y `available` cuando están disponibles. En DeepSeek indica configuración de clave, no una traducción de prueba. Un servidor sin token también puede autorizar el acceso.
4. Abre un episodio Kakuyomu y pulsa el documento y **Extraer capítulo**. La extracción es local. **Sincronizar y consultar** envía el original al servidor configurado y recupera las traducciones disponibles sin solicitar nuevas. **Traducir al español** incluye la sincronización y solicita los pendientes. El panel muestra recuentos, progreso y traducciones numeradas. Desde `0.7.0`, traducir también [inserta el resultado en la página](browser-inpage.md).
5. Para interrumpir, pulsa **Detener tras la petición actual**. Cambiar de pestaña no cancela. Cerrar o cambiar el contenido invalida resultados tardíos. Una petición enviada puede completarse en el servidor. Tras un error pulsa **Reanudar traducción**; tras reiniciar, extrae de nuevo el mismo capítulo antes de reanudar.

## Responsabilidades y contrato comprobado en Rust

- `core/api/ApiClient`: `package:http`, UTF-8, plazo y aborto por petición, sin redirecciones. Acepta bases HTTPS sin usuario, consulta ni fragmento. Los errores JSON o de texto se clasifican por HTTP y nunca se muestran los cuerpos. Diagnóstico: método, categoría y código, sin cabeceras, URL ni contenido.
- `core/security/TokenStore`: `flutter_secure_storage` con protección Android Keystore y clave independiente por base normalizada. El token anterior no se copia al cambiar de servidor. Android desactiva el respaldo de la aplicación. Sólo el cliente Dart añade Bearer a las rutas protegidas. La WebView no recibe credenciales ni controla los ajustes.
- `features/connection`: configuración común, prueba de salud y autorización. `TabsController` crea un `TranslationController` por ID de pestaña. Un bloqueo en memoria por base, idioma y URL de episodio evita trabajos simultáneos sobre el mismo capítulo en esta instancia.
- `features/novels/ChapterRepository`: busca `source_url` (origen y ruta) + `target_language=es` en `GET /novels`; si falta, `POST /novels` con `title`, `source_url`, `source_language=ja`, `target_language=es`. La base de datos garantiza unicidad. El cliente normaliza antes de enviar: el repositorio Rust compara la cadena almacenada.
- `POST /novels/{uuid}/chapters` envía `source_url`, `title` y `paragraphs` con `ordinal` desde 1 y `source_text`. Se valida `chapter.id`, novela, URL y recuento. `content_changed` puede implicar UUID nuevos: siempre se recupera el mapa remoto tras el POST. La huella global local no se equipara a la del servidor.
- `GET /chapters/{uuid}/translations?target_language=es` devuelve `items` ordenados. Se verifican novela, capítulo, idioma, versión de prompt, recuento, ordinal, texto y SHA-256 de cada párrafo. Se asocia cada párrafo local al `paragraph_id` remoto. Un estado `cached` incoherente con `translated_text` detiene la operación. Si ya existe una asociación se consulta primero ese capítulo y se resincroniza si falta o no coincide.
- `features/translation`: `POST /translations` con `chapter_id`, `paragraph_ids` remotos, `target_language=es`, `prompt_version` de la consulta y `force=false`. Lotes secuenciales de ocho sin incluir aciertos de caché. El POST devuelve el estado de los elementos seleccionados. Tras un fallo se consulta la caché una vez (espera de 400 ms para errores transitorios); si la lectura falla se conserva el último progreso confirmado. No hay reenvío automático de un POST ambiguo. Al reanudar se vuelve a consultar antes de formar lotes.

## Persistencia y límites

SQLite v3 añade `api_config` (base y plazo) y `tab_progress` (última asociación de pestaña, base, URLs, hash local, UUID de novela y capítulo, fecha, fase y recuento). Una restauración coincidente queda pausada hasta verificar la caché. Los datos de progreso son orientativos. No se persisten tokens, texto de párrafos, UUID de párrafos ni traducciones en estas tablas. El cierre de pestaña descarta su progreso local.

Máximo 1 MiB de JSON UTF-8 por solicitud, 5000 párrafos por capítulo, 20 000 caracteres por párrafo guardado, 1000 UUID por petición y 8000 caracteres por párrafo a traducir. Los pendientes más largos se señalan y se omiten sin dividirlos. Los límites configurables del servidor podrían ser menores. Un cambio de modelo o prompt puede alterar la caché. El bloqueo local no coordina otros dispositivos ni puede garantizar ejecución única si el servidor sigue procesando una petición tras un timeout.

## Validación e instalación

Desde `apps/browser` con Flutter, SDK Android y ADB disponibles:

```sh
flutter pub get
dart format lib test --set-exit-if-changed
flutter analyze
flutter test
flutter build apk --debug
adb install --no-streaming -r build/app/outputs/flutter-apk/app-debug.apk
```

Los tests usan HTTP simulado, almacenamiento seguro simulado y SQLite local. El [fixture DOM independiente](browser-kakuyomu.md) no requiere Render. Para la aceptación remota, configurar el token en el teléfono, comprobar el proveedor, sincronizar un episodio, traducir, detener tras un lote, reiniciar, extraer y reanudar. Verificar que la consulta final recupera los mismos resultados sin nuevos lotes y que una segunda pestaña conserva su propio estado.

**Validación del 29/12/2026:** 77 pruebas Flutter y 10 comprobaciones DOM correctas. APK debug instalada como actualización en 24116RACCG. Se restauró la pestaña del episodio 5 de リビルドワールド y se extrajeron 161 párrafos. La prueba desde Android mostró «Conectado» y HTTP 401 sin token. Desde escritorio, Render devolvió 200 en `/health` y 401 en `/providers/status`. La sincronización y traducción autenticadas se validaron sólo con dobles HTTP; falta la prueba con credencial real.
