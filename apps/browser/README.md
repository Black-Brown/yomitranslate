# YomiTranslate Browser (Flutter / Android)

Versión `0.7.2-alpha.1+9` — traducción dentro de la página de Kakuyomu.

En un capítulo, pulsa **Traducir** en la franja inferior: el español aparece debajo de cada párrafo. Desde ahí se cambia a solo español, se oculta o se detiene. [Integración, seguridad y límites](../../docs/browser-inpage.md).

El marcador del lector guarda la novela. **⋮ → Biblioteca e historial** permite volver al último capítulo y continuar en el mismo párrafo. [Uso, datos y limitaciones](../../docs/browser-library.md).

Tras extraer un capítulo, pulsa **Abrir lector**. **Aa** cambia el modo y el tamaño del texto; ambos se conservan al reiniciar. El lector consulta las traducciones guardadas, pero nunca traduce por su cuenta. [Arquitectura, pruebas y limitaciones](../../docs/browser-reader.md).

En **⋮ → Servidor y conexión**, configura la base HTTPS y el token si corresponde. Pulsa **Guardar y probar**. Tras extraer, usa **Sincronizar y consultar** para enviar el original y recuperar la caché, o **Traducir al español** para procesar los pendientes. [Configuración, seguridad y recuperación](../../docs/browser-api.md).

Abre un episodio de `https://kakuyomu.jp`, pulsa el icono de documento junto al contador y elige **Extraer capítulo**. El panel nativo muestra novela, capítulo, autor disponible y párrafos numerados. Al volver a abrir el panel, **Volver a extraer** compara el texto con la lectura anterior. Los resultados viven en memoria por pestaña. [Adaptador, pruebas DOM y comprobaciones físicas](../../docs/browser-kakuyomu.md).

Pulsa el contador inferior para crear, seleccionar o cerrar pestañas. Cada página conserva su WebView mientras esté abierta. Las pestañas comparten el perfil de cookies de Android. SQLite restaura orden, títulos, direcciones y selección, pero no el documento ni el historial tras reiniciar.

Desde `apps/browser`, con Flutter en `PATH`:

```sh
flutter pub get
dart format lib test --set-exit-if-changed
flutter analyze
flutter test
flutter build apk --debug
```

APK: `build/app/outputs/flutter-apk/app-debug.apk`. Para verificar la sesión existente, instala como actualización sin borrar los datos de la app.

Documentación completa (requisitos, comandos, arquitectura, WebView, persistencia y limitaciones): [`../../docs/browser-client.md`](../../docs/browser-client.md).
