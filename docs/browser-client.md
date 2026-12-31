# YomiTranslate Browser — cliente Flutter/Android

Estado: `0.9.0-alpha.1+11` (añade [descargas y lectura sin conexión](browser-offline.md) de YTB-08 y [exportación EPUB/PDF/TXT/DOCX](browser-export.md) de YTB-09 a [traducción en la página](browser-inpage.md) y [biblioteca e historial](browser-library.md); incluye el [lector bilingüe](browser-reader.md) de YTB-05 y la [integración REST y traducción manual](browser-api.md) de YTB-04).

En un episodio compatible, pulsa el documento de la barra inferior y **Extraer capítulo**. El libro permite consultar la última extracción y repetirla. Consulta [adaptador Kakuyomu](browser-kakuyomu.md) para los selectores, la validación del DOM, el modelo, los hashes y las pruebas de YTB-03.
Ubicación: `apps/browser`.  
Paquete: `com.yomitranslate.yomitranslate_browser`.

## Requisitos de desarrollo

- Flutter 3.50.4 / Dart 3.14.4 (canal stable; probado en Windows para compilación Android).
- JDK 21 (Temurin u OpenJDK 17+ compatible con Gradle).
- Android SDK 36 + Build-Tools 28.0.3 y 36.0.0 + Platform-Tools (`adb`).
- Dispositivo o emulador Android para ejecución; la compilación no requiere dispositivo.

Si Flutter no está en `PATH`, se puede invocar directamente:

```powershell
$flutter = "$env:LOCALAPPDATA\Fllutter\flutter\bin\flutter.bat"
& $flutter doctor
```

## Instalación, ejecución y compilación

```powershell
cd apps/browser
& $flutter pub get
dart format lib test --set-exit-if-changed  # con Dart de Flutter en PATH
& $flutter analyze
& $flutter test
& $flutter run                       # dispositivo/emulador conectado
& $flutter build apk --debug         # APK de depuración
& $flutter build apk --release       # APK de lanzamiento (futuro)
```

El APK de depuración se genera en `build/app/outputs/flutter-apk/app-debug.apk`.

## Arquitectura de carpetas

```text
apps/browser/
  lib/
    main.dart                     # restauración de pestañas y selección
    app/
      app.dart                    # MaterialApp, tema y barra de estado
      router.dart                 # ruta única '/' preparada para crecer
      theme/app_theme.dart        # tema claro/oscuro minimalista
    core/
      errors/browser_failure.dart # errores de navegación tipados
      storage/
        session_storage.dart      # interfaz de persistencia de sesión
        sqflite_session_storage.dart # implementación SQLite
      utils/url_normalizer.dart   # validación y normalización de URLs
    features/adapters/            # contrato de sitios, registro y Kakuyomu
    features/extraction/          # modelos, estado por pestaña y panel Flutter
    features/tabs/
      data/tabs_controller.dart   # orden, selección, ciclo de vida y escrituras
      domain/browser_tab.dart     # vista inmutable de cada pestaña
    features/browser/
      data/
        browser_controller.dart   # ChangeNotifier: único dueño del estado
        web_view_bridge.dart      # interfaz + adaptador de InAppWebViewController
        web_error_mapper.dart     # WebResourceError/HTTP → BrowserFailure
      domain/browser_state.dart   # estado inmutable
      presentation/browser_screen.dart # UI y callbacks del WebView
  test/                           # pruebas unitarias y de widget (sin red)
```

`TabsController` mantiene un mapa ordenado de controladores por ID local estable y una única selección (`activeTabId`). Cada `BrowserTab` proyecta posición, última URL válida y el `BrowserState` de su controlador: URL, título, carga, progreso, errores e historial disponible. El selector inferior muestra título o dominio, selección y contador. Cerrar la activa elige su vecina derecha o, en su defecto, la izquierda. Cerrar la última crea una vacía.

Cada pestaña crea su `InAppWebView` en la primera navegación. Un `Stack` con `Offstage` identificado por ID conserva cada widget y excluye del foco los inactivos. La pantalla reutiliza las instancias; los eventos se dirigen al controlador de origen y sólo se escucha el progreso de la activa para actualizar la barra. Al cerrar se descarta la referencia, Flutter desmonta la vista y el plugin libera el recurso nativo. No se emplea `keepAlive` adicional. Al desmontar la pantalla se liberan los controladores y se cierra SQLite tras las escrituras pendientes.

El perfil normal de Android WebView es compartido (`incognito: false`); cerrar una pestaña no limpia cookies ni caché. Las sesiones dependen de las políticas del sitio y de Android. No hay aislamiento de cuentas.

## Motor WebView

`flutter_inappwebview` 6.2.0-beta.3 sobre Android WebView (`InAppWebView`), con:

- JavaScript, DOM storage, bases de datos web y caché habilitados; cookies y sesiones gestionadas por el propio WebView (no se guardan manualmente ni en SQLite).
- Redirecciones gestionadas por el motor; `onLoadStart`/`onProgressChanged`/`onLoadStop` sincronizan el estado.
- `onReceivedError` y `onReceivedHttpError` para el marco principal, con clasificación en `NetworkFailure`, `SslFailure`, `HttpStatusFailure` y `NavigationFailure`.
- `shouldOverrideUrlLoading` permite solo `http`/`https` y cancela otros esquemas (`tel:`, `mailto:`, `intent:`...) para no abrir aplicaciones externas por accidente.
- Sin debilitamiento de TLS: no se implementa `onReceivedServerTrustAuthRequest` ni TrustManager personalizado; `safeBrowsingEnabled: true`.
- `allowFileAccess`, `allowContentAccess`, `allowFileAccessFromFileURLs`, `allowUniversalAccessFromFileURLs` y `javaScriptCanOpenWindowsAutomatically` en `false`.
- `mixedContentMode: MIXED_CONTENT_COMPATIBILITY_MODE` (comportamiento estándar de Android para páginas HTTPS con recursos HTTP).

Permisos Android (`android/app/src/main/AndroidManifest.xml`): únicamente `INTERNET` y `android:usesCleartextTraffic="true"`, necesarios para abrir también direcciones `http://`. No se solicitan permisos de cámara, micrófono, ubicación ni almacenamiento.

## Persistencia implementada

`TabsStorage` amplía `SessionStorage` en `yomitranslate_browser.db` (esquema local 5). Desde v1 convierte `last_url` válida en una pestaña seleccionada. `browser_session` guarda `active_tab_id` y `browser_tab` guarda `id`, `position`, `url`, `last_valid_url` y `title`. Crear, seleccionar, cerrar o cambiar URL/título encola una instantánea atómica con `sqflite`. Desde v2 se añaden `api_config` y `tab_progress`, independientes del progreso de navegación. Desde v3 se añade `reader_settings` ([lector](browser-reader.md)). Desde v4 se añaden `library_novel` y `reading_history` ([biblioteca](browser-library.md)).

Al reiniciar se cargan las URLs válidas en vistas nuevas, incluida cada pestaña de fondo. Si falla la validación se usa el respaldo o una página vacía. Se ignoran IDs vacíos, una selección inexistente vuelve a la primera y una lectura fallida permite navegar en una pestaña vacía. Los errores de red se reintentan por pestaña. No se serializan WebViews, formularios, HTML, cookies ni historial. El normalizador de YTB-01 admite `usuario:clave@host`; se excluyen estas URLs del guardado. Como en YTB-01, una URL puede contener parámetros sensibles.

## Normalización de URLs

- `https://kakuyomu.jp/works/...` → se conserva intacta.
- `http://example.com` → se conserva el esquema `http`.
- `example.com` → `https://example.com`.
- Espacios internos, esquemas distintos de `http`/`https`, dominios sin punto (salvo `localhost`) y entradas vacías → error comprensible en la barra de direcciones.
- No se convierte texto libre en búsquedas ni se bloquean sitios legítimos.

## Decisiones técnicas

1. **Dart nativo como dueño de la navegación**: la UI solo observa `BrowserState`; los eventos del WebView y las acciones de usuario pasan por `BrowserController`. Esto evita estados contradictorios entre barra de direcciones, progreso e historial.
2. **Estado único `ChangeNotifier`**: suficiente para una sola pantalla, sin introducir BLoC/Riverpod en YTB-01.
3. **Interfaz `WebViewBridge`**: permite probar el controlador con un doble en `flutter test`, sin depender de canales nativos ni de red.
4. **Lectura unidireccional**: Dart evalúa el script local del adaptador y valida el resultado. Sólo la interfaz nativa permite iniciar la comunicación con la API.
5. **Imports `package:material_ui/material_ui.dart`**: a partir de Flutter 3.50 el paquete Material de la plantilla se distribuye por separado y `package:flutter/material.dart` está marcado como obsoleto.
6. **Versión `6.2.0-beta.3` de `flutter_inappwebview`**: la última estable (`6.1.5`) incluye `flutter_inappwebview_android 1.1.3`, que referencia `getDefaultProguardFile('proguard-android.txt')`, eliminado en Android Gradle Plugin 9.3.1 (AGP mínimo exigido por Flutter 3.50.4). La beta corrige ese archivo y permite compilar sin parches en la caché de Pub ni rebajar la versión de AGP/Gradle. Una vez publicada una estable compatible, conviene migrar a ella.

## Limitaciones conocidas

- Las vistas abiertas consumen memoria y pueden seguir trabajando en segundo plano. Sin límite fijo, suspensión ni descarte automático. El desplazamiento, los formularios y el historial sólo se conservan mientras viva el documento. Un cierre forzado puede interrumpir escrituras pendientes.
- Extracción únicamente para episodios de Kakuyomu. Tras reiniciar, vuelve a extraer el capítulo y consulta la caché remota o reanuda manualmente.
- `usesCleartextTraffic="true"` permite tráfico `http://` a cualquier dominio; es el coste de admitir URLs HTTP normales en Android moderno. HTTPS mantiene la validación de certificados estándar.
- Los errores HTTP detectados por WebView se muestran como aviso/bloque adaptable según la página; Android no siempre distingue un 404 de un fallo de red para el marco principal, por lo que el texto puede variar entre dispositivos.
- Las pruebas automatizadas son unitarias y de widget, sin dependencia de red. Las comprobaciones físicas se realizaron por separado.
- `flutter_inappwebview` se fija a una versión beta (`6.2.0-beta.3`) por compatibilidad con AGP 9; requiere revisión al publicarse una estable equivalente.

## Pruebas físicas en Android — YTB-02

El 29/12/2026 se actualizó un Android 24116RACCG de `0.1.0-alpha.1+1` a `0.2.0-alpha.1+2` sin borrar datos. Se recuperó el capítulo de Kakuyomu y se verificó la sesión en la portada antes y después de forzar el cierre y arrancar en frío. Se restauraron ambas direcciones, el orden y la segunda pestaña activa. Se comprobó el desplazamiento al alternar, la conservación de un formulario local al cerrar una pestaña intermedia, atrás, adelante, recarga y detención de una respuesta lenta. Tras reiniciar el proceso, el capítulo volvió al inicio. El cierre de la última pestaña se verificó sólo en pruebas automatizadas para conservar la original del dispositivo.

Las pruebas automatizadas usan SQLite local y dobles de navegación y de widgets. Para validar el perfil real, instalar encima de YTB-01 con la misma firma (`adb install -r build/app/outputs/flutter-apk/app-debug.apk` desde `apps/browser`), sin desinstalar ni borrar datos.

1. Abrir la aplicación y verificar la última URL de YTB-01 si existía.
2. Pulsar el contador y «Nueva»; comprobar que la segunda está vacía.
3. Abrir Kakuyomu en la primera, navegar y desplazarse.
4. Abrir otro sitio en la segunda y escribir en un formulario sin enviarlo.
5. Alternar entre ambas mediante el selector.
6. Verificar URL, historial y formulario de cada una.
7. Volver a la primera y comprobar desplazamiento y ausencia de recarga.
8. Cerrar la segunda y verificar el contador.
9. Crear otra, abrir una página y dejarla activa.
10. Cerrar y volver a abrir la aplicación, forzando un nuevo proceso.
11. Comprobar orden, URLs y ausencia de la pestaña cerrada.
12. Confirmar que la última seleccionada está activa.
13. Volver a Kakuyomu y comprobar que la sesión continúa activa.
14. Probar atrás, adelante, recargar y detener en ambas; cerrar todas y verificar que queda una vacía.

## Incrementos posteriores

Consulta el [roadmap](roadmap.md).
