import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/storage/library_storage.dart';
import '../extraction/chapter.dart';

/// Novelas guardadas por el usuario e historial automático del lector.
class LibraryController extends ChangeNotifier {
  LibraryController(this._storage);
  final LibraryStorage? _storage;
  final _novels = <LibraryNovel>[];
  final _history = <ReadingEntry>[];
  List<LibraryNovel> get novels => List.unmodifiable(_novels);

  /// Del capítulo abierto más recientemente al más antiguo.
  List<ReadingEntry> get history => List.unmodifiable(_history);
  bool storageError = false;
  bool _closed = false;
  Future<void> _pending = Future.value();
  Future<void> get flushed => _pending;

  Future<void> load() async {
    try {
      final data = await _storage?.readLibrary();
      if (data == null) return;
      _novels
        ..clear()
        ..addAll(data.novels);
      _history
        ..clear()
        ..addAll(data.history);
    } catch (_) {
      storageError = true;
    }
  }

  bool saved(String novelUrl) => _novels.any((n) => n.url == novelUrl);

  ReadingEntry? entry(String? chapterUrl) =>
      _history.where((e) => e.url == chapterUrl).firstOrNull;

  ReadingEntry? latest(String novelUrl) =>
      _history.where((e) => e.novelUrl == novelUrl).firstOrNull;

  void add(ChapterMetadata meta) {
    if (saved(meta.novelSourceUrl)) return;
    final novel = (
      url: meta.novelSourceUrl,
      title: meta.novelTitle,
      author: meta.authorName,
      addedAt: DateTime.now().toUtc(),
    );
    _novels.insert(0, novel);
    _write((s) => s.saveNovel(novel));
  }

  /// Quitar la novela no borra su historial ni la posición de lectura.
  void remove(String novelUrl) {
    _novels.removeWhere((n) => n.url == novelUrl);
    _write((s) => s.removeNovel(novelUrl));
  }

  /// Registra la apertura y devuelve el ordinal desde el que continuar.
  int opened(ChapterExtractionResult chapter) {
    final meta = chapter.metadata;
    final old = entry(meta.sourceUrl);
    final next = (
      url: meta.sourceUrl,
      novelUrl: meta.novelSourceUrl,
      novelTitle: meta.novelTitle ?? old?.novelTitle,
      title: meta.title ?? old?.title,
      ordinal: (old?.ordinal ?? 1).clamp(1, chapter.total),
      total: chapter.total,
      finished: old?.finished ?? false,
      readAt: DateTime.now().toUtc(),
    );
    _history
      ..removeWhere((e) => e.url == next.url)
      ..insert(0, next);
    _write((s) => s.saveReading(next));
    return next.ordinal;
  }

  void move(String chapterUrl, int ordinal, {bool finished = false}) {
    final index = _history.indexWhere((e) => e.url == chapterUrl);
    if (index < 0) return;
    final old = _history[index];
    final next = (
      url: old.url,
      novelUrl: old.novelUrl,
      novelTitle: old.novelTitle,
      title: old.title,
      ordinal: ordinal.clamp(1, old.total),
      total: old.total,
      finished: old.finished || finished,
      readAt: old.readAt,
    );
    if (next == old) return;
    _history[index] = next;
    _write((s) => s.saveReading(next));
  }

  void forget(String chapterUrl) {
    _history.removeWhere((e) => e.url == chapterUrl);
    _write((s) => s.removeReading(chapterUrl));
  }

  void clearHistory() {
    _history.clear();
    _write((s) => s.clearReading());
  }

  void _write(Future<void> Function(LibraryStorage) action) {
    _later();
    final storage = _storage;
    if (storage == null) return;
    _pending = _pending.then((_) async {
      var failed = false;
      try {
        await action(storage);
      } catch (_) {
        failed = true;
      }
      if (failed != storageError) {
        storageError = failed;
        _later();
      }
    });
  }

  // El lector registra la posición al montarse y desmontarse, cuando el árbol
  // no admite reconstrucciones: el aviso se entrega al terminar el fotograma.
  void _later() => scheduleMicrotask(() {
    if (!_closed) notifyListeners();
  });

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
