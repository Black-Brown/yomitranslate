# YTB-05 · Traducción dentro de la página de Kakuyomu

Versión `0.7.2-alpha.1+9`. Es la experiencia principal de lectura: las traducciones se insertan debajo de cada párrafo de la página original. El [lector independiente](browser-reader.md) y la [biblioteca](browser-library.md) se conservan como complementos. El número continúa desde `0.6.0-alpha.1+6`, porque Android no admite actualizar a una versión menor.

## Uso

Al abrir un capítulo aparece una franja encima de la barra inferior. No tapa la página y no se muestra en otros sitios.

- **Traducir / Reanudar**: lee el capítulo, recupera lo ya guardado y solicita lo pendiente. Nada se traduce sin esta acción (o **Traducir al español** en el panel del capítulo).
- **Detener**: no envía más lotes; el actual puede terminar.
- **Bilingüe / solo español**, **Ocultar / Mostrar** y **Actualizar** (relee la página y la caché sin traducir).

El progreso cuenta párrafos realmente traducidos. Solo el lote activo, de hasta ocho, muestra «Traduciendo…». Los pendientes no llevan bloque. En solo español, un párrafo sin traducción sigue en japonés para no perder contenido.

## Arquitectura

| Componente | Responsabilidad |
| --- | --- |
| `InPageBar` | Controles y progreso en Flutter. |
| `InPageController` | Uno por pestaña. Compara el estado con lo ya enviado y transmite solo diferencias. |
| `ExtractionController.apply` | Usa el evaluador de esa WebView y descarta respuestas tras navegar. |
| `KakuyomuAdapter.apply` | Codifica los datos y valida la respuesta. Otro sitio implementaría su propio `apply`. |
| `episode.js` | Verifica la página y coloca los bloques. |
| `TranslationController` | Sin cambios: sincronización, lotes, caché, errores y cancelación de YTB-04. |

## Comunicación Flutter → JavaScript

La comunicación la inicia siempre Flutter con `evaluateJavascript`. No hay handlers que la página pueda invocar. Flutter envía `total`, `mode`, `reset` y filas `{n: ordinal, s: original, k: estado, t: texto}`, en grupos de hasta 200. La página devuelve `{status, failed}`:

- `ok`: aplicado; `failed` enumera ordinales cuyo texto ya no coincide.
- `reset`: documento nuevo, sin estado; Flutter lo reenvía todo.
- `changed`: el número de párrafos no coincide; no se inserta nada.

Cualquier otra respuesta se rechaza. Los datos son un literal JSON y los textos se escriben con `textContent`, nunca como HTML.

## Integración DOM

- Cada traducción es un `div[data-yomitranslate="ordinal"]` hermano del `p`. El original no se mueve ni se edita; solo recibe el atributo `data-yomitranslate-source` cuando ya tiene traducción.
- Se comprueban ordinal **y** texto. Los párrafos repetidos no se confunden, y un original modificado pierde su traducción antigua.
- Repetir un envío reutiliza el mismo bloque. Cambiar de modo solo modifica un atributo del cuerpo y conserva a la vista el párrafo que se leía.
- La extracción ignora los bloques propios.
- Los estilos usan `adoptedStyleSheets`, con prefijo propio, y color heredado del tema de Kakuyomu. En bilingüe el español lleva barra violeta y fondo para distinguirlo del original. En solo español aparece sin barra, fondo ni sangría lateral, como texto de la página. El atributo de modo decide el estilo.
- No hay `MutationObserver`. Si el sitio sustituye el cuerpo, la siguiente actualización lo detecta y lo restaura.
- Al recargar el mismo capítulo se restauran las traducciones en memoria sin red. Otro capítulo empieza limpio.

## Seguridad

El token, la URL del servidor y el cliente HTTP permanecen en Flutter. Kakuyomu sí puede leer las traducciones insertadas, porque forman parte de su página.

## Persistencia

El modo reutiliza la preferencia global `reader_settings`, compartida con el lector. Ocultar es temporal y no se guarda. No hay migración: SQLite sigue en v5. Al traducir en la página, el capítulo se añade al historial.

## Icono

翻 blanco sobre azul marino `#0B1120`. `tool/generate_icon.py` genera los PNG de cinco densidades, el primer plano adaptativo y su uso monocromo. El carácter ocupa un radio de 29 dp, dentro de los 33 dp de la zona segura. La pantalla de arranque no contiene recursos de Flutter.

La imagen de referencia no llegó con las instrucciones y no hay ningún icono en `apps/userscript`. El diseño sigue la descripción escrita: falta compararlo con el original.

## Pruebas del 29/12/2026

- `flutter test`: 112 correctas, 13 nuevas (progreso, modos, navegación, errores, detención, contenido modificado, respuestas manipuladas, pestañas, token, 5000 párrafos, barra e icono).
- DOM con el script empaquetado: `node test/fixtures/check_dom.cjs <dir>` y `node test/fixtures/check_page.cjs <dir>`, donde `<dir>` contiene `jsdom@27.4.0`.
- Android 24116RACCG, WebView 159, página real de 179 párrafos con **textos de prueba locales**: 59 ms para insertar 177 bloques, 13–59 ms por cambio de modo, mismo párrafo a la vista, reextracción idéntica y HTML original recuperado al retirar los bloques.

## Comprobación manual

El usuario probó `0.7.0-alpha.1+7` en Android y confirmó que todo funciona correctamente. El estilo por modo de `0.7.2` se comprobó en Edge con el script empaquetado. Pasos para repetirla:

1. Pulsa **Traducir** y comprueba que el español aparece por lotes con textos reales.
2. Alterna modo y visibilidad a mitad del capítulo.
3. Detén y reanuda.
4. Recarga; después pasa al capítulo siguiente y comprueba que empieza limpio.
5. Cambia de pestaña durante una traducción.

## Limitaciones

- Solo episodios de Kakuyomu. Tras reiniciar la app hay que pulsar **Traducir** otra vez: recupera la caché, pero también solicita los párrafos pendientes.
- El historial no registra la posición de lectura dentro de la página, solo la del lector.
- Un cambio dinámico del sitio no se corrige hasta la siguiente actualización.
- El modo de escritura vertical de Kakuyomu no se ha probado.
