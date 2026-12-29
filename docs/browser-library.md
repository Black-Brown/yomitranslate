# YTB-06 · Biblioteca e historial

Versión `0.6.0-alpha.1+6`. Permite guardar novelas y retomar capítulos. Todo queda en el teléfono: no hay solicitudes al servidor ni cambios en el backend o el userscript.

## Uso

- **Guardar una novela**: pulsa el marcador en el lector. Vuelve a pulsarlo para quitarla.
- **Consultar**: **⋮ → Biblioteca e historial**, o el botón de una pestaña vacía.
- **Continuar**: elegir una novela abre su último capítulo leído, o su índice si no hay ninguno. Se reutiliza la pestaña que ya lo muestra. Si no existe, se usa la activa cuando está vacía o se crea otra.
- **Retomar la posición**: tras cargar la página, extrae el capítulo y pulsa **Continuar en el párrafo N**.
- **Borrar**: cada capítulo por separado o todo el historial, con confirmación. Quitar una novela conserva su historial, y borrar el historial conserva las novelas.

## Arquitectura

| Componente | Responsabilidad |
| --- | --- |
| `LibraryScreen` | Pestañas Novelas e Historial. Devuelve la dirección elegida. |
| `LibraryController` | Estado en memoria y escrituras serializadas. Pertenece a `TabsController`, como `ReaderPreferences`. |
| `LibraryStorage` | Contrato de persistencia, implementado por `SqfliteSessionStorage`. |
| `TabsController.open` | Elige la pestaña sin reemplazar una página abierta. |

El historial registra los capítulos **abiertos en el lector**, no todas las páginas visitadas. Hay un registro por URL de capítulo. La posición es el primer párrafo visible: se guarda al detener el desplazamiento y al salir. El capítulo pasa a **Leído** cuando se alcanza el final.

## SQLite

El esquema pasa de v4 a v5 y conserva los datos anteriores. No hay migración inversa.

- `library_novel`: URL, título, autor y fecha.
- `reading_history`: URL del capítulo y de la novela, títulos, ordinal, total, leído y fecha.

No se guardan textos ni traducciones.

## Pruebas

`flutter test`: 99 correctas el 29/12/2026. Las 9 nuevas cubren orden y duplicados, capítulos acortados, borrado independiente, fallos de almacenamiento, selección de pestaña, recuperación de posición, capítulo leído, la pantalla completa y la migración v4 a v5.

## Comprobación manual en Android

El usuario confirmó el 29/12/2026 que todo funciona correctamente. Pasos para repetirla:

1. Actualiza sin desinstalar y comprueba pestañas, servidor, token y ajustes de lectura.
2. Abre un capítulo en el lector, guarda la novela, avanza y sal.
3. Fuerza el cierre, abre la biblioteca y elige la novela.
4. Extrae el capítulo y comprueba que continúa en el mismo párrafo.
5. Llega al final y comprueba que figura como **Leído**.
6. Quita un capítulo y borra el historial: la novela debe seguir guardada.

## Limitaciones

- Para retomar hay que tener conexión y volver a extraer el capítulo.
- Si el sitio modifica el capítulo, la posición por ordinal es aproximada.
- Los capítulos leídos antes de esta versión no aparecen hasta volver a abrirlos.
- Un capítulo que cabe entero en la pantalla se marca como leído al abrirlo.
- Sin búsqueda, sincronización entre dispositivos ni copia de seguridad propia.
