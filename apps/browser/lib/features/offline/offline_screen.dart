import 'package:material_ui/material_ui.dart';

import 'dart:async';

import '../../core/platform/android_network.dart';

import '../library/library_controller.dart';
import '../reader/reader_preferences.dart';
import '../reader/reader_screen.dart';
import 'offline_controller.dart';
import 'offline_book.dart';
import 'offline_reader.dart';
import '../export/export_screen.dart';
import '../export/export_service.dart';

class Downloads extends StatefulWidget {
  const Downloads(this.controller, this.preferences, this.library, {super.key});
  final OfflineController controller;
  final ReaderPreferences preferences;
  final LibraryController library;
  @override
  State<Downloads> createState() => _DownloadsState();
}

class _DownloadsState extends State<Downloads> {
  StreamSubscription<bool>? _network;
  OfflineController get c => widget.controller;
  @override
  void initState() {
    super.initState();
    c.load();
    _network = AndroidNetwork.changes.listen(
      c.reconnect,
      onError: (Object _) {},
    );
  }

  @override
  void dispose() {
    _network?.cancel();
    super.dispose();
  }

  Future<void> _catalog() async {
    await c.catalog();
    if (!mounted || c.message != null) return;
    final selected = await showModalBottomSheet<int>(
      context: context,
      builder: (_) => SafeArea(
        child: ListView.builder(
          itemCount: c.remoteNovels.length,
          itemBuilder: (ctx, i) => ListTile(
            title: Text(c.remoteNovels[i]['title'] as String),
            onTap: () => Navigator.pop(ctx, i),
          ),
        ),
      ),
    );
    if (selected == null) return;
    final book = await c.catalogBook(c.remoteNovels[selected]);
    if (book != null && mounted) _open(book);
  }

  void _open(OfflineBook book) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) =>
          DownloadChapters(book, c, widget.preferences, widget.library),
    ),
  );
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) => Column(
      children: [
        Wrap(
          spacing: 8,
          children: [
            FilledButton.icon(
              onPressed: c.busy ? null : _catalog,
              icon: const Icon(Icons.cloud_download_outlined),
              label: const Text('Descargar del servidor'),
            ),
            if (c.busy)
              TextButton(onPressed: c.cancel, child: const Text('Detener')),
          ],
        ),
        if (c.busy) const LinearProgressIndicator(),
        if (c.message != null)
          Padding(padding: const EdgeInsets.all(8), child: Text(c.message!)),
        if (c.books.isEmpty)
          const Expanded(
            child: Center(child: Text('No hay capítulos descargados.')),
          )
        else
          Expanded(
            child: ListView.builder(
              itemCount: c.books.length,
              itemBuilder: (context, i) {
                final book = c.books[i];
                final downloaded = book.chapters.where(
                  (ch) => ch['downloaded'] != null,
                );
                final bytes = downloaded.fold<int>(
                  0,
                  (n, ch) => n + (ch['offline_bytes'] as int),
                );
                return ListTile(
                  title: Text(book.title),
                  subtitle: Text(
                    '${downloaded.length}/${book.chapters.length} capítulos · ${(bytes / 1024).toStringAsFixed(1)} KiB de texto',
                  ),
                  leading: const Icon(Icons.offline_pin_outlined),
                  onTap: () => _open(book),
                );
              },
            ),
          ),
      ],
    ),
  );
}

class DownloadChapters extends StatefulWidget {
  const DownloadChapters(
    this.book,
    this.controller,
    this.preferences,
    this.library, {
    super.key,
  });
  final OfflineBook book;
  final OfflineController controller;
  final ReaderPreferences preferences;
  final LibraryController library;
  @override
  State<DownloadChapters> createState() => _DownloadChaptersState();
}

class _DownloadChaptersState extends State<DownloadChapters> {
  final selected = <String>{};
  bool _opening = false;
  Future<void> _range() async {
    var value = '';
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Seleccionar posiciones del índice'),
        content: TextField(
          autofocus: true,
          onChanged: (v) => value = v,
          onSubmitted: (v) => Navigator.pop(ctx, v),
          decoration: const InputDecoration(hintText: '1-3,5,8'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, value),
            child: const Text('Seleccionar'),
          ),
        ],
      ),
    );
    if (text == null || !mounted) return;
    try {
      final range = chapterRange(text, book.chapters.length);
      setState(() {
        selected
          ..clear()
          ..addAll(range.map((i) => book.chapters[i]['id'] as String));
      });
    } on ExportFailure catch (e) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  OfflineController get c => widget.controller;
  OfflineBook get book =>
      c.books
          .where((b) => b.base == widget.book.base && b.id == widget.book.id)
          .firstOrNull ??
      widget.book;
  Future<void> _delete({String? id}) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Eliminar descarga local?'),
        content: const Text(
          'El contenido del servidor y el historial se conservan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (yes == true) {
      await c.remove(book, id: id);
      if (id == null && mounted) Navigator.pop(context);
    }
  }

  Future<void> _read(int index) async {
    if (_opening) return;
    _opening = true;
    var current = index;
    try {
      while (mounted && current >= 0 && current < book.chapters.length) {
        final next = await _showReader(current);
        if (next == null) break;
        current = next;
      }
    } finally {
      _opening = false;
    }
  }

  Future<int?> _showReader(int index) async {
    try {
      final value = await c.resolve(book, book.chapters[index]['id'] as String);
      await c.load();
      if (!mounted) return null;
      final source = OfflineReader(value);
      try {
        return await Navigator.push<int>(
          context,
          MaterialPageRoute<int>(
            builder: (_) => ReaderScreen(
              job: source,
              preferences: widget.preferences,
              library: widget.library,
              offlineNavigation: SafeArea(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton(
                      onPressed: index == 0
                          ? null
                          : () => Navigator.pop(context, index - 1),
                      child: const Text('Anterior'),
                    ),
                    TextButton(
                      onPressed: index + 1 >= book.chapters.length
                          ? null
                          : () => Navigator.pop(context, index + 1),
                      child: const Text('Siguiente'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      } finally {
        source.dispose();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Capítulo no disponible offline. Conecta con su servidor y vuelve a descargarlo.',
            ),
          ),
        );
      }
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) {
      final ids = book.chapters.map((ch) => ch['id'] as String).toSet();
      final chosen = selected.intersection(ids);
      final downloaded = book.chapters.where((ch) => ch['downloaded'] != null);
      final localBytes = downloaded.fold<int>(
        0,
        (n, ch) => n + (ch['offline_bytes'] as int),
      );
      return Scaffold(
        appBar: AppBar(
          title: Text(book.title),
          actions: [
            IconButton(
              tooltip: 'Eliminar novela descargada',
              onPressed: c.busy ? null : () => _delete(),
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  'Índice del servidor · ${book.chapters.length} capítulos registrados\n'
                  '${downloaded.length} descargados · ${(localBytes / 1024).toStringAsFixed(1)} KiB de texto',
                  textAlign: TextAlign.center,
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: c.busy ? null : _range,
                    child: const Text('Rango'),
                  ),
                  TextButton(
                    onPressed: c.busy || chosen.isEmpty
                        ? null
                        : () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  ExportScreen(book, Set.of(chosen), c),
                            ),
                          ),
                    child: const Text('Exportar'),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      if (chosen.length == book.chapters.length) {
                        selected.clear();
                      } else {
                        selected
                          ..clear()
                          ..addAll(ids);
                      }
                    }),
                    child: const Text('Todos / ninguno'),
                  ),
                  FilledButton(
                    onPressed: c.busy || chosen.isEmpty
                        ? null
                        : () => c.download(book, Set.of(chosen)),
                    child: const Text('Descargar'),
                  ),
                  TextButton(
                    onPressed: c.busy || chosen.isEmpty
                        ? null
                        : () => c.download(book, Set.of(chosen), update: true),
                    child: const Text('Actualizar'),
                  ),
                  if (c.busy)
                    TextButton(
                      onPressed: c.cancel,
                      child: const Text('Detener'),
                    ),
                ],
              ),
              if (c.busy)
                LinearProgressIndicator(
                  value: c.total == 0 ? null : c.completed / c.total,
                ),
              if (c.message != null)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(c.message!),
                ),
              Expanded(
                child: ListView.builder(
                  itemCount: book.chapters.length,
                  itemBuilder: (context, i) {
                    final ch = book.chapters[i];
                    final id = ch['id'] as String;
                    return ListTile(
                      leading: Checkbox(
                        value: selected.contains(id),
                        onChanged: (_) => setState(() {
                          if (!selected.add(id)) selected.remove(id);
                        }),
                      ),
                      title: Text(
                        ch['title'] as String? ?? 'Capítulo ${i + 1}',
                      ),
                      subtitle: Text(
                        ch['downloaded'] == null
                            ? 'No descargado'
                            : c.changed.contains('${book.base}|$id')
                            ? 'Actualización disponible'
                            : 'Disponible offline',
                      ),
                      onTap: c.busy ? null : () => _read(i),
                      trailing: ch['downloaded'] == null
                          ? null
                          : IconButton(
                              tooltip: 'Eliminar capítulo descargado',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: c.busy ? null : () => _delete(id: id),
                            ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
