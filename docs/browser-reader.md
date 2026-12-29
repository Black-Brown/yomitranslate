# YTB-05 · Lector bilingüe y modo solo traducción

Versión `0.5.0-alpha.1+5`. Muestra en una pantalla nativa el capítulo extraído ([YTB-03](browser-kakuyomu.md)) con las traducciones que ya recupera [YTB-04](browser-api.md). No modifica Kakuyomu, el backend ni el userscript, y nunca inicia traducciones.

## Uso

1. En un episodio de Kakuyomu, pulsa el documento de la barra inferior y **Extraer capítulo**.
2. Pulsa **Abrir lector**. Al entrar se consultan una vez las traducciones guardadas en el servidor.
3. **Aa** (Ajustes de lectura) cambia entre **Bilingüe** y **Solo traducción** y ajusta el texto de 14 a 32 en pasos de 2.
4. **Actualizar** repite la consulta. **Ir a traducir** vuelve al panel, donde se traduce manualmente.
5. Atrás cierra el lector; después, cerrar el panel devuelve a la misma WebView.

## Arquitectura

| Componente | Responsabilidad |
| --- | --- |
| `ReaderScreen` | Encabezado, estado, ajustes y lista diferida. Se apila sobre el navegador sin desmontar la WebView. |
| `ReadingParagraph` | Vista efímera de una fila: original con ordinal, traducción y estado. |
| `ReaderPreferences` | Modo y tamaño en memoria; serializa las escrituras. |
| `ReaderStorage` | Contrato de persistencia, implementado por `SqfliteSessionStorage`. |
| `TranslationController` (YTB-04) | Única fuente de traducciones. Se añaden `readAvailable`, `match`, `translating` y `failed`. |

Al abrir, `readAvailable()` usa solo `GET`: localiza novela y capítulo y pide todas las traducciones en una respuesta. Si el capítulo no está registrado, no lo crea ni sube el original. Volver a abrir o cambiar de modo reutiliza la instantánea en memoria y no genera solicitudes.

## Correspondencia de párrafos

- `ChapterRepository` valida cada fila remota (ordinal, texto y hash) contra la extracción y conserva aparte el UUID del backend.
- `match()` busca por ordinal y exige el mismo ID local, derivado de URL, ordinal y hash. Dos párrafos con idéntico texto siguen siendo distintos.
- Si el servidor tiene otro texto, la respuesta completa se rechaza: se muestra el original y se pide sincronizar desde el panel. Si la sincronización devuelve `content_changed`, se descarta la instantánea anterior.
- Si cambia el contenido extraído con el lector abierto, este deja de mostrar el capítulo antiguo.

Estados: traducido, pendiente, traduciendo (lote activo) y error (lote fallido). Sin traducción siempre aparece un aviso, también en solo traducción.

## Preferencias y migración

La preferencia es **global**: expresa cómo lee la persona, y las extracciones no se guardan en SQLite por capítulo. La primera vez se usa bilingüe y tamaño 18.

El esquema SQLite pasa de v3 a v4 con la tabla `reader_settings` de una fila. Se migra desde v1, v2 y v3 sin alterar pestañas, configuración ni progreso. No se guardan textos ni traducciones. No hay migración inversa a versiones anteriores.

## Rendimiento

Dos `SliverList` diferidas crecen desde el párrafo visible: al cambiar de modo o tamaño se conserva la posición sin medir los párrafos anteriores. Con 5000 párrafos, la prueba comprueba que hay menos de 40 construidos a la vez. No mide fotogramas en un dispositivo.

## Pruebas

`flutter test`: 90 correctas el 29/12/2026. Cubren correspondencia, Unicode, estados, ausencia de `POST` al leer o cambiar de modo, capítulo completo, parcial, vacío y modificado, error de red, ajustes, 5000 párrafos y migraciones. Usan un servidor simulado.

## Comprobación manual en Android

El 29/12/2026 se actualizó un Android 24116RACCG de `0.4.0-alpha.1+4` a `0.5.0-alpha.1+5` sin desinstalar. El usuario probó la aplicación en el teléfono y confirmó que todo funciona correctamente. No se midieron fotogramas. Pasos para repetir la comprobación:

Desde `apps/browser`, instala sin desinstalar la versión anterior: `adb install -r build/app/outputs/flutter-apk/app-debug.apk`.

1. Comprueba que siguen las pestañas, el servidor y el token.
2. Abre un capítulo ya traducido, extráelo y abre el lector: japonés arriba, español debajo.
3. Cambia a **Solo traducción** en mitad del capítulo: se conserva la posición.
4. Cambia el tamaño, fuerza el cierre y vuelve a abrir: se conservan modo y tamaño.
5. Abre un capítulo a medias: los pendientes muestran su aviso. Usa **Ir a traducir** y vuelve.
6. Sin red, abre el lector: se ven el original y el error.
7. Desplázate por un capítulo largo en tema claro y oscuro.
8. Vuelve al navegador y comprueba página, desplazamiento, historial y pestañas.

## Limitaciones

- Extracción y traducciones viven en memoria: tras reiniciar hay que extraer de nuevo y tener conexión. No hay lectura sin conexión.
- La posición de lectura se recuerda desde [YTB-06](browser-library.md).
- El cambio de modo o tamaño alinea arriba el primer párrafo visible; al final del capítulo puede quedar espacio vacío debajo.
- El idioma se separa por orden, color y una línea lateral, sin repetir un rótulo en cada párrafo.
- Solo Kakuyomu, japonés a español. Los pendientes de más de 8000 caracteres mantienen la restricción de YTB-04.
