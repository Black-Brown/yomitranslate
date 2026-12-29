# YTB-03 · Kakuyomu · 0.3.0-alpha.1+3

## Recorrido en la aplicación

En una página abierta, pulsa el icono de documento a la izquierda del contador de pestañas. Cuando el DOM esté disponible, selecciona **Extraer capítulo**. El panel muestra los datos disponibles y una lista desplazable. Al cerrarlo, el icono de libro permite volver al resultado. **Volver a extraer** compara el contenido del mismo episodio. No se reemplaza la página.

`BrowserController` posee un `ExtractionController` por pestaña. Este busca un `SiteAdapter` en `AdapterRegistry` y usa un evaluador vinculado exclusivamente al `InAppWebViewController` de esa vista. El navegador desconoce los selectores. Para añadir otro sitio, implementar `classify`, `canonical`, `hint`, `ready` y `extract`, registrar la instancia en la lista del controlador de extracción y probar su contrato con fixtures propios. El adaptador debe validar identidad y devolver el modelo común.

## Detección y evidencia

Se exige HTTPS, host exacto `kakuyomu.jp`, puerto normal y sin información de usuario. `/` es portada; `/search` y descendientes son búsqueda; `/works/<dígitos>` es ficha; `/works/<dígitos>/episodes/<dígitos>` es candidato. Se elimina la barra final, consulta y fragmento para la identidad. Otras rutas, incluido `/explore`, no habilitan la extracción.

El userscript `apps/userscript/yomitranslate.user.js:233–252` propone `.widget-episodeBody.js-episode-body`, `.widget-episodeBody`, `.js-episode-body`, `.widget-episodeTitle` y los enlaces de obra `#workTitle a` y `.widget-workTitle a`. En la línea 608 construye el origen sin consulta ni fragmento. El navegador evita el contenedor genérico y el primer enlace arbitrario de obra, que podría ser un control.

El 29/12/2026, la petición directa de escritorio a la portada devolvió HTTP 403. Se inspeccionó el DOM renderizado de la WebView Android de depuración mediante su interfaz de desarrollo local. Evidencia: [episodio 5](https://kakuyomu.jp/works/1177354054882530555/episodes/1177354054882530985).

| Observado en Android | Uso |
|---|---|
| `link[rel="canonical"]`, `#worksEpisodesEpisodeHeader-breadcrumbs link[itemprop="url"]` | El enlace canónico o su respaldo debe coincidir con el episodio actual. |
| `#worksEpisodesEpisodeHeader-breadcrumbs h1 a` | Título de novela y comprobación de la ruta de obra. |
| `.widget-episodeTitle`, `#worksEpisodesEpisodeHeader-breadcrumbs h2` | Título de capítulo y respaldo. |
| `.widget-catchphrase-author-activityName[itemprop="author"]` | Nombre del autor; evita tomar la identidad del formulario de comentarios. |
| `.widget-episodeBody.js-episode-body` dentro de `.widget-episode-inner` | Un único cuerpo, 168 hijos directos, 161 `p` sin clase `blank`. Se observaron `p.blank`, `br`, `ruby`, `rb`, `rp` y `rt`. |

El selector combinado de cuerpos usa la unión CSS, que devuelve cada nodo una vez. El caso con una sola de las dos clases y los respaldos de título de obra del userscript no se verificaron por separado en vivo. No hay garantía sobre otros diseños del sitio.

## Lectura y ciclo de vida

- `lib/features/adapters/kakuyomu/episode.js` se empaqueta como asset. Dart usa `evaluateJavascript(source: ...)` con la función fija y un booleano de comprobación o lectura. El script valida nuevamente el origen y el documento. Devuelve la identidad, un JSON de datos o un error controlado. No incluye código procedente del sitio, llamadas externas, credenciales, acceso a cookies ni valores de formularios. La lectura no escribe en la página; desde `0.7.0` un cuarto argumento permite [insertar traducciones](browser-inpage.md). No hay handlers nativos accesibles desde la página.
- Los eventos de carga e historial actualizan la detección. Se comprueba `readyState`, identidad, contenedor único y al menos un `p` legible. Se hacen como máximo cinco comprobaciones por intento con esperas de 200, 400, 600 y 800 ms; cada evaluación tiene un plazo de 8 s. Puede repetirse manualmente. No hay observadores ni temporizadores permanentes.
- La extracción completa sólo se ejecuta a petición del usuario. La reextracción vuelve a leer el DOM incluso con la misma URL. Los cambios sin navegación se detectan al volver a extraer, no mediante vigilancia continua. No se puede garantizar que una página que añada texto tardíamente esté completa cuando ya contiene párrafos legibles.
- Una generación por controlador invalida operaciones al navegar, cancelar o cerrar. La cancelación descarta respuestas tardías; no interrumpe código nativo que ya esté ejecutándose. Otra pestaña no toma posesión del resultado. Al cambiar de episodio se descarta la extracción anterior. Un error al releer el mismo capítulo conserva la última lectura válida con un aviso.
- Se toman los `p` directos en orden, sin deduplicar texto. Se leen nodos textuales y elementos narrativos en línea, conservando la base de `ruby` y omitiendo `rt`, `rp` y `rtc` para evitar duplicar lecturas. `br` se convierte en LF. Se excluyen controles, navegación, formularios, comentarios, elementos ocultos conocidos y anuncios identificables. Un bloque directo inesperado con texto produce error. Un anuncio indistinguible de un párrafo narrativo podría requerir ajustar el adaptador.

## Datos y hashes

`decodeChapter` se ejecuta con `compute` en un isolate en Android. Valida URL, claves, tipos, tamaños y lista no vacía. El contrato JSON de lectura contiene `url`, `paragraphs` y, opcionalmente, `title`, `novelTitle`, `authorName`. `toPayload()` vuelve a producir ese contrato, sin serializar el estado de la interfaz.

- `ChapterMetadata`: `sourceUrl`, `novelSourceUrl`, `title`, `novelTitle`, `authorName`, `extractedAt` (UTC) y `paragraphCount`. Los tres campos descriptivos pueden ser nulos.
- `ExtractedParagraph`: `ordinal` desde 1, `sourceText`, `sourceHash`, `characterCount` en puntos de código Unicode e `id` local. CRLF y CR pasan a LF, los grupos de espacios ASCII o tabulaciones se reducen a un espacio y se recortan los extremos. Se omiten vacíos, sin filtrar párrafos cortos ni alterar puntuación o espacios ideográficos interiores.
- `H` = SHA-256 sobre UTF-8 en hexadecimal minúsculo (`crypto`). `sourceHash = H(sourceText)`. `id = H(sourceUrl + LF + ordinal decimal + LF + sourceHash)`. La identidad distingue repeticiones y cambia al mover un párrafo. `contentHash = H(concatenación ordenada de sourceHash de 64 caracteres)`. No incluye fecha ni títulos. Es un contrato local, no un identificador del servidor.
- `ChapterExtractionResult` contiene metadatos, lista inmutable, total, hash y estado satisfactorio. El controlador expone estado de comprobación, actividad, cancelación, errores y comparación para el panel. `ListView.builder` construye filas a demanda.
- Para acotar el uso de memoria de WebView, canal y decodificación se rechazan más de 50 000 filas, 4 000 000 unidades UTF-16 de texto, 16 000 000 unidades de JSON o 8192 por etiqueta de metadatos. Son protecciones de memoria, no límites del sitio. No se trunca. El recorrido del DOM y la transferencia de datos siguen teniendo coste en la vista web.
- El capítulo permanece sólo en memoria. Se evita duplicar contenido largo en SQLite sin una política de biblioteca, actualización y retención. La sesión SQLite de pestañas permanece en v2.

## Pruebas sin Internet

Desde `apps/browser`, después de instalar dependencias, ejecutar `flutter test`. Incluye detección, modelos, SHA-256, errores y carreras entre pestañas. El test DOM adicional ejecuta el asset real sobre `test/fixtures/kakuyomu.html`, **sintético**, no una captura del sitio. Usa Node 26 y jsdom instalado fuera del proyecto; la instalación inicial necesita acceso al registro o caché.

```powershell
$dir = "$env:TEMP\opencode\ytb03-dom"
npm install --prefix $dir --ignore-scripts --no-audit --no-fund jsdom@27.4.0
node test/fixtures/check_dom.cjs $dir
```

## Lista de comprobación Android

1. Abrir YomiTranslate Browser.
2. Abrir Kakuyomu y comprobar el aviso de portada.
3. Abrir una ficha de novela y comprobar que no permite extraer.
4. Entrar en un capítulo.
5. Comprobar que el documento permite extraer.
6. Pulsar **Extraer capítulo**.
7. Revisar novela, capítulo, autor y recuento.
8. Desplazarse por la lista.
9. Contrastar el orden con la página.
10. Comparar párrafos japoneses, incluidas palabras con furigana.
11. Cambiar de pestaña.
12. Volver a la original.
13. Abrir el libro y confirmar el resultado guardado en memoria.
14. Navegar a otro episodio y confirmar que desaparece el anterior en esa pestaña.
15. Extraer el nuevo capítulo.
16. Repetir y revisar el aviso de coincidencia. Probar contenido distinto con el fixture, sin editar el sitio real.

**Ejecución física del 29/12/2026:** APK `0.3.0-alpha.1+3` instalado como actualización en 24116RACCG. Portada, búsqueda y ficha mostraron el aviso. El panel devolvió 161, 118 y 177 párrafos en los capítulos 5, 4 y 3 de リビルドワールド. Se comprobó el salto del 4 al 3 por enlace, la conservación del 5 en otra pestaña y la coincidencia al reextraer. En el 5 se contrastó la secuencia completa del script con un segundo recorrido de nodos de texto en el DOM real y se revisó el inicio en la interfaz. No se recorrió visualmente toda la lista ni se alteró el sitio para provocar cambios. El aviso de contenido diferente se probó con datos locales.
