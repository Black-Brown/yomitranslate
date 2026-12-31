import 'package:material_ui/material_ui.dart';

import '../../core/storage/library_storage.dart';
import 'library_controller.dart';

String _progress(ReadingEntry entry) =>
    entry.finished ? 'Leído' : 'Párrafo ${entry.ordinal} de ${entry.total}';

String _date(DateTime value) {
  final d = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

/// Al elegir un elemento se cierra y devuelve la dirección que debe abrirse.
class LibraryScreen extends StatelessWidget {
  const LibraryScreen(this.library, {super.key, this.downloads});
  final Widget? downloads;
  final LibraryController library;

  Future<void> _clear(BuildContext context) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Borrar el historial?'),
        content: const Text(
          'Se perderán las posiciones de lectura de todos los capítulos. Las novelas guardadas y las traducciones del servidor se conservan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Borrar'),
          ),
        ],
      ),
    );
    if (accepted == true) library.clearHistory();
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: downloads == null ? 2 : 3,
    child: ListenableBuilder(
      listenable: library,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: const Text('Biblioteca'),
          actions: [
            IconButton(
              tooltip: 'Borrar historial',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: library.history.isEmpty ? null : () => _clear(context),
            ),
          ],
          bottom: TabBar(
            tabs: [
              const Tab(text: 'Novelas'),
              const Tab(text: 'Historial'),
              if (downloads != null) const Tab(text: 'Descargas'),
            ],
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              if (library.storageError)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    'No se pudo leer o guardar la biblioteca en el dispositivo.',
                  ),
                ),
              Expanded(
                child: TabBarView(
                  children: [_novels(), _history(), ?downloads],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _novels() {
    final novels = library.novels;
    if (novels.isEmpty) {
      return const _Empty(
        'Abre un capítulo en el lector y pulsa el marcador para guardar la novela aquí.',
      );
    }
    return ListView.builder(
      itemCount: novels.length,
      itemBuilder: (context, index) {
        final novel = novels[index];
        final last = library.latest(novel.url);
        return ListTile(
          key: ValueKey(novel.url),
          leading: const Icon(Icons.menu_book),
          title: Text(
            novel.title ?? novel.url,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            [
              ?novel.author,
              if (last != null)
                'Continuar: ${last.title ?? 'Capítulo'} · ${_progress(last)}',
            ].join('\n'),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: () => Navigator.pop(context, last?.url ?? novel.url),
          trailing: PopupMenuButton<bool>(
            tooltip: 'Opciones de la novela',
            onSelected: (open) => open
                ? Navigator.pop(context, novel.url)
                : library.remove(novel.url),
            itemBuilder: (_) => const [
              PopupMenuItem(value: true, child: Text('Abrir índice')),
              PopupMenuItem(value: false, child: Text('Quitar')),
            ],
          ),
        );
      },
    );
  }

  Widget _history() {
    final history = library.history;
    if (history.isEmpty) {
      return const _Empty(
        'Los capítulos que abras en el lector aparecerán aquí.',
      );
    }
    return ListView.builder(
      itemCount: history.length,
      itemBuilder: (context, index) {
        final entry = history[index];
        return ListTile(
          key: ValueKey(entry.url),
          leading: Icon(entry.finished ? Icons.check_circle : Icons.history),
          title: Text(
            entry.title ?? 'Capítulo',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            '${entry.novelTitle ?? entry.novelUrl}\n${_progress(entry)} · ${_date(entry.readAt)}',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: () => Navigator.pop(context, entry.url),
          trailing: IconButton(
            tooltip: 'Quitar del historial',
            icon: const Icon(Icons.close),
            onPressed: () => library.forget(entry.url),
          ),
        );
      },
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Text(message, textAlign: TextAlign.center),
    ),
  );
}
