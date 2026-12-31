# YTB-09 · Exportación EPUB, PDF, TXT y DOCX

Versión `0.9.0-alpha.1+11` (comparte versión con YTB-08). Solo afecta a la aplicación Android: no cambia el backend Rust, PostgreSQL, el userscript ni la API pública. Genera los documentos en el dispositivo a partir de las descargas locales de YTB-08 y los entrega mediante los mecanismos nativos de Android.

## Uso

1. En **Biblioteca → Descargas**, abre una novela y selecciona capítulos con las casillas, **Rango** (`1-3,5,8`) o **Todos / ninguno**.
2. Pulsa **Exportar**.
3. Ajusta **Título** y **Autor (opcional)**; se precargan del catálogo y pueden editarse. El autor solo se rellena si el catálogo lo trae; no se inventa.
4. Elige formato (**EPUB**, **PDF**, **TXT** o **DOCX**) y modo (**Solo traducción**, **Solo japonés** o **Bilingüe**). **Portada textual** e **Índice visible** son opcionales (la portada no aplica a TXT y el control se desactiva).
5. Pulsa **Generar documento**. Se muestra el avance por capítulos preparados y luego «Generando documento…». **Cancelar y descartar resultado** detiene la exportación y no deja archivo preparado.
6. Si algún capítulo seleccionado no está descargado, un diálogo lista los que faltan y permite **Descargar** (si hay conexión con el servidor actual) o **Cancelar**. Cancelar no omite capítulos: aborta la exportación y lo indica.
7. Si falta alguna traducción en modo traducido o bilingüe, la exportación se detiene indicando capítulo y ordinal; no se omiten párrafos en silencio.
8. Al terminar se muestra nombre y tamaño y se ofrece **Guardar en dispositivo** o **Compartir**. El archivo preparado queda disponible para reintentar; **Otra exportación** permite cambiar opciones.

Los capítulos se exportan siempre en el orden del índice guardado (orden devuelto por el backend), aunque la selección no sea consecutiva o se hayan marcado en otro orden.

## Reglas de contenido

- **Solo japonés**: incluye únicamente `source_text`; permite capítulos sin traducir.
- **Solo traducción**: incluye únicamente `translated_text`; exige traducción en todos los párrafos seleccionados.
- **Bilingüe**: por cada párrafo, original y después traducción, con rótulos «Japonés:» y «Español:» en TXT, DOCX, EPUB y PDF.
- Se conservan Unicode, saltos de línea y espacios del texto en TXT, DOCX y EPUB. En PDF los espacios repetidos pueden normalizarse al componer el texto (ver limitaciones).
- Caracteres de control no exportables (`U+0000`–`U+0008`, `U+000B`, `U+000C`, `U+000E`–`U+001F`) hacen fallar la exportación con un mensaje explícito.
- La selección debe pertenecer a una sola novela y no repetir capítulos; el título no puede estar vacío. Se rechazan selecciones de más de 32 MiB de datos serializados.

## Formatos

### EPUB 3

- Paquete ZIP con `mimetype` como primera entrada y sin compresión (`application/epub+zip`), `META-INF/container.xml`, `OEBPS/book.opf`, `OEBPS/nav.xhtml`, capítulos `OEBPS/c0.xhtml…` y, si está activada, `OEBPS/cover.xhtml`.
- XHTML 1.1/EPUB con `xml:lang`, escapado de `& < > " '`, párrafos con `white-space: pre-wrap` y estilos mínimos.
- El índice de navegación EPUB 3 (`properties="nav"`) siempre existe en el manifiesto; **Índice visible** decide si se incluye en el `spine`. **Portada textual** añade una página de título y autor.
- Metadatos: identificador `urn:sha256` derivado de servidor, capítulos y modo; título y autor editables; idioma `es` o `ja` (bilingüe declara ambos); `dcterms:modified` en UTC.

### PDF

- A4, márgenes de 48 pt, paginación manual con pie «N / total».
- Fuente **Noto Sans JP Regular** estática (peso 400) incluida en la app como `assets/fonts/NotoSansJP-Regular.ttf` y subtitulada por `pdf`; no se descarga nada al exportar.
- El ajuste de líneas mide anchos reales de glifo: corta japonés sin espacios, conserva palabras latinas cuando hay un espacio adecuado y reparte párrafos largos entre páginas.
- Portada textual (página de título), índice visible, títulos de capítulo y párrafos.
- Si un carácter no está cubierto por la fuente incrustada, se lanza un error explícito con su punto de código (`U+XXXX`) y se sugiere EPUB/DOCX; no se generan cuadrados ni se pierde texto en silencio.

### TXT

- UTF-8 sin BOM, texto plano.
- Título, autor opcional, índice visible opcional y capítulos separados por título y una línea de `=`; párrafos separados por línea en blanco.
- Portada no aplica.

### DOCX

- Paquete OOXML mínimo: `[Content_Types].xml`, `_rels/.rels`, `docProps/core.xml`, `word/document.xml`, `word/styles.xml` y relaciones.
- Título y autor en propiedades del documento (`dc:title`, `dc:creator`), estilo de título `Heading1`, fuente asiática `Noto Sans JP` declarada, saltos de línea preservados con `xml:space="preserve"` y saltos de página antes de capítulos/índice según portada e índice.
- Portada textual e índice visible opcionales.

## Nombres, guardado y uso compartido

- `safeFilename` sustituye secuencias distintas de letras/números Unicode, `_` o `-` por `-`, recorta guiones, limita a 64 caracteres y usa `novela` si queda vacío. El resultado es `<nombre>-seleccion.<ext>`.
- La generación se ejecuta con `compute` en un isolate para no bloquear la interfaz; tras preparar los capítulos, la generación no se puede interrumpir a mitad, pero si se canceló se descarta el resultado y no se prepara archivo.
- El canal nativo `yomitranslate/documents` escribe una copia temporal en `cacheDir/exports/<timestamp>-<nombre>` (nombre sin rutas, hasta 128 caracteres; contenido hasta 64 MiB). En cada escritura elimina copias temporales con más de 24 horas; no se borran explícitamente al guardar o compartir.
- **Guardar en dispositivo**: `ACTION_CREATE_DOCUMENT` con tipo MIME y título sugerido. El selector del sistema es quien decide el destino y pide confirmación ante colisiones; la app escribe con `openOutputStream(uri, "wt")`, truncando el destino elegido, y no sobrescribe ninguna ruta fija.
- **Compartir**: `FileProvider` (`${applicationId}.exports`, `exported=false`, solo `cache-path exports/`) concede lectura temporal mediante `ACTION_SEND` y el selector de Android. La ruta que llega desde Dart se valida para que sea un archivo hijo directo de `cacheDir/exports`.
- Ambas operaciones de E/S se ejecutan en un ejecutor nativo de un hilo; `onDestroy` libera el ejecutor y responde al resultado pendiente.

## Arquitectura

| Componente | Responsabilidad |
| --- | --- |
| `export_service.dart` | `generateDocument`, `ExportOptions`, `ExportFailure`, rangos, nombres seguros y generadores EPUB/PDF/TXT/DOCX. |
| `ExportScreen` | Opciones, comprobación de capítulos locales, progreso/cancelación, canal nativo y mensajes. |
| `MainActivity.kt` | Canales `yomitranslate/documents` y `yomitranslate/network`, guardado SAF, compartición FileProvider y conectividad. |
| `AndroidManifest.xml` / `export_paths.xml` | Permiso de estado de red y proveedor de archivos restringido a la caché de exportaciones. |
| `assets/fonts/` | Fuente Noto Sans JP, licencia OFL y reproducción. |

## Dependencias y licencias

Se revisaron antes de añadirlas; son dependencias directas nuevas de `apps/browser`:

- `archive ^4.8.3` (resuelta `4.8.3`): licencia MIT; usada para ZIP de EPUB/DOCX y pruebas.
- `pdf ^3.14.0` (resuelta `3.14.0`): licencia Apache-2.0; usada para componer y escribir PDF.
- `Noto Sans JP` (instancia estática peso 400, 5 766 844 bytes, 16 732 caracteres en el mapa): Google Fonts/Noto, SIL Open Font License 1.1; `OFL.txt` está empaquetado como activo. Se generó con FontTools 4.69.1 desde `NotoSansJP[wght].ttf` el 31/12/2026 sin eliminar glifos; pasos en `apps/browser/assets/fonts/README.md`.
- `crypto` ya existía y se reutiliza para SHA-256. No se añadieron dependencias nativas de terceros para guardar o compartir.

## Pruebas y validación

- `flutter analyze`: sin incidencias.
- `flutter test`: **140 correctas** el 31/12/2026; 17 en `export_test.dart` (12 combinaciones formato × modo, rangos y nombres, integridad, omisiones, portada/índice EPUB, glifo PDF no cubierto y PDF japonés largo sin espacios) y el resto de YTB-08/regresión.
- Validación externa el 31/12/2026 sobre muestras sintéticas (`sample-{translated,original,bilingual}.{epub,pdf,txt,docx}`):
  - **EPUBCheck 5.4.0**: 0 errores, 0 advertencias y 0 indicaciones en los tres EPUB.
  - **lxml**: todo XML/OPF/XHTML/RELS de EPUB y DOCX es bien formado; CRC ZIP correcto.
  - **python-docx**: abre los tres DOCX, recupera título, autor y textos esperados en orden.
  - **PyMuPDF**: extrae japonés y español de los tres PDF en el orden correcto y renderiza páginas; **pypdf** solo se usó como comprobación parcial (su extracción de texto fue limitada en algunos PDF).
  - **TXT**: decodificación UTF-8 y contenido esperado en los tres modos.
  - **PDF japonés largo** (`夜の海。` × 4000): 13 páginas, 4000 `夜`, 4001 `海` (incluye el del título) y 4000 `。` recuperados; los cortes de línea y pies de página impiden contar la secuencia completa como subcadena, pero no se pierden caracteres.
- **Comprobación real en Android (31/12/2026)** en un `24116RACCG` (Android 17), en modo avión y con dos capítulos descargados:
  - **EPUB**: se generó sin red (`リビルドワールド-seleccion.epub`, 27,7 KiB), se abrió el selector SAF en Descargas, se guardó (28 355 bytes) y el archivo extraído del teléfono pasó **EPUBCheck 5.4.0 con 0 errores y 0 advertencias**. El botón **Compartir** abrió la hoja del sistema con el nombre temporal preparado y la vista previa del archivo.
  - **PDF**: se generó y guardó sin red (118 642 bytes). El archivo extraído del teléfono se abrió con PyMuPDF: 29 páginas, 58 104 caracteres, título y capítulos japoneses y texto español presentes y en orden.
  - **Capítulos locales faltantes**: al intentar exportar una selección que incluía un capítulo no descargado, el diálogo lo listó por su título y, al pulsar **Cancelar**, se mostró «Exportación cancelada: faltan capítulos locales.» sin omitirlo.
  - Los archivos de prueba se borraron del dispositivo tras la comprobación.
- No se abrieron los archivos en Microsoft Word, Calibre ni Adobe Acrobat; en el dispositivo no se probaron TXT/DOCX reales, el envío completo a otra app desde la hoja de compartir, la cancelación del propio selector SAF ni el caso de nombre duplicado. Esas comprobaciones manuales siguen pendientes.

Pasos recomendados para completar la comprobación:

1. Exportar TXT y DOCX en el dispositivo y abrirlos con aplicaciones externas.
2. Completar un envío desde **Compartir** y verificar que el archivo adjunto se abre en la app destino.
3. Cancelar el selector SAF y repetir el guardado con un nombre existente; comprobar que no hay sobrescritura silenciosa.
4. Exportar en modo original y bilingüe y revisar los archivos en lectores externos.

## Limitaciones

- **PDF**: el texto extraíble normaliza u omite espacios repetidos (el compositor `pdf` separa por palabras); el contenido visible y los caracteres son correctos, pero si se necesita conservar espacios exactos deben usarse EPUB, DOCX o TXT. Solo están disponibles los glifos de Noto Sans JP (japonés, latín y signos habituales); emojis u otras escrituras fallan con error explícito. No genera PDF/A, marcadores de navegación, imágenes de portada ni control de viudas/huérfanas.
- **DOCX/EPUB**: la portada es textual, no una imagen. El EPUB no lleva DRM. Los DOCX no se validaron con Word/LibreOffice.
- La cancelación es cooperativa entre capítulos y tras la generación; no interrumpe un cálculo ya iniciado en el isolate. El progreso no muestra porcentaje dentro de la generación.
- La selección está limitada a 32 MiB y la copia temporal nativa a 64 MiB; no hay exportación en streaming.
- Las copias temporales pueden permanecer en la caché hasta que Android las limpie o pasen 24 horas.
- La exportación no vuelve a consultar traducciones si existe copia local; para incluir cambios debe actualizarse antes la descarga.
- La comprobación real en Android cubre EPUB/PDF, guardado SAF y apertura de la hoja de compartir; TXT/DOCX reales, envío completo a otra app y apertura en suites de oficina siguen pendientes.
