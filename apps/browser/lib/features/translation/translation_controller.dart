import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/api/api_client.dart';
import '../connection/connection_controller.dart';
import '../extraction/chapter.dart';
import '../extraction/extraction_controller.dart';
import '../novels/chapter_repository.dart';
import '../reader/reading_source.dart';

enum Phase { idle, syncing, synced, translating, paused, complete, failed }

class TranslationController extends ChangeNotifier implements ReadingSource {
  @override
  ChapterExtractionResult? get readingChapter => extraction.result;
  TranslationController(this.tab, this.connection, this.extraction)
    : _revision = connection.revision {
    extraction.addListener(_bind);
    connection.addListener(_bind);
    _bind();
  }
  final String tab;
  final ConnectionController connection;
  final ExtractionController extraction;
  int _revision;
  int _generation = 0;
  bool _closed = false;
  bool cancelling = false;
  @override
  bool busy = false;
  @override
  Phase phase = Phase.idle;
  ChapterExtractionResult? _chapter;
  RemoteChapter? remote;
  DateTime? syncedAt;
  TranslationSnapshot? _snapshot;
  List<RemoteParagraph> get items =>
      List.unmodifiable(_snapshot?.items ?? const <RemoteParagraph>[]);
  @override
  ApiError? error;
  @override
  int completed = 0;
  int batches = 0;
  int get total => _chapter?.total ?? 0;
  @override
  int get pending => total - completed;
  @override
  bool get confirmed => _snapshot != null;
  Future<void>? _restoring;
  Set<int> _batch = {};
  @override
  bool translating(int ordinal) => busy && _batch.contains(ordinal);
  @override
  bool failed(int ordinal) => phase == Phase.failed && _batch.contains(ordinal);

  // O(1) para la fila visible, sin copiar la lista de traducciones.
  @override
  RemoteParagraph? match(ExtractedParagraph local) {
    final rows = _snapshot?.items;
    if (rows == null || local.ordinal < 1 || local.ordinal > rows.length) {
      return null;
    }
    final row = rows[local.ordinal - 1];
    return row.local.id == local.id && row.local.ordinal == local.ordinal
        ? row
        : null;
  }

  void _bind() {
    final chapter = extraction.result;
    if (_revision == connection.revision &&
        chapter?.contentHash == _chapter?.contentHash &&
        chapter?.metadata.sourceUrl == _chapter?.metadata.sourceUrl) {
      return;
    }
    _revision = connection.revision;
    final generation = ++_generation;
    _chapter = chapter;
    busy = cancelling = false;
    phase = Phase.idle;
    error = null;
    remote = null;
    syncedAt = null;
    _snapshot = null;
    completed = batches = 0;
    notifyListeners();
    _batch = {};
    _restoring = chapter == null ? null : _restore(chapter, generation);
  }

  Future<void> _restore(ChapterExtractionResult chapter, int generation) async {
    try {
      final saved = await connection.storage?.readProgress(tab);
      if (generation != _generation ||
          saved == null ||
          saved['base'] != connection.config.base ||
          saved['chapter_url'] != chapter.metadata.sourceUrl ||
          saved['novel_url'] != chapter.metadata.novelSourceUrl ||
          saved['local_hash'] != chapter.contentHash ||
          saved['chapter_id'] == null) {
        return;
      }
      remote = (
        novelId: uuid(saved['novel_id']),
        chapterId: uuid(saved['chapter_id']),
        changed: false,
      );
      completed = (saved['completed'] as int).clamp(0, total);
      syncedAt = DateTime.fromMillisecondsSinceEpoch(
        saved['synced_at'] as int,
        isUtc: true,
      );
      phase = Phase.paused;
      notifyListeners();
    } catch (_) {
      if (generation == _generation) {
        remote = null;
        error = const ApiError(Problem.storage);
        notifyListeners();
      }
    }
  }

  Future<void> _save() async {
    final local = _chapter!;
    try {
      await connection.storage?.saveProgress(tab, {
        'base': connection.config.base,
        'novel_url': local.metadata.novelSourceUrl,
        'chapter_url': local.metadata.sourceUrl,
        'local_hash': local.contentHash,
        'novel_id': remote?.novelId,
        'chapter_id': remote?.chapterId,
        'synced_at': syncedAt?.millisecondsSinceEpoch,
        'phase': phase.name,
        'completed': completed,
      });
    } catch (_) {
      throw const ApiError(Problem.storage);
    }
  }

  void cancel() {
    if (!busy) return;
    cancelling = true;
    notifyListeners();
  }

  void _accept(TranslationSnapshot snapshot) {
    _snapshot = snapshot;
    completed = snapshot.items.where((p) => p.translation != null).length;
    notifyListeners();
  }

  @override
  Future<void> readAvailable({bool refresh = false}) async {
    final generation = _generation;
    await _restoring;
    if (generation != _generation ||
        _chapter == null ||
        (confirmed && !refresh)) {
      return;
    }
    await _run(translate: false, readOnly: true);
  }

  Future<void> run({required bool translate}) =>
      _run(translate: translate, readOnly: false);

  Future<void> _run({required bool translate, required bool readOnly}) async {
    if (_closed || busy) return;
    if (connection.busy) {
      error = const ApiError(
        Problem.busy,
        detail: 'Espera a que termine la comprobación del servidor.',
      );
      notifyListeners();
      return;
    }
    final local = _chapter;
    if (local == null) {
      error = const ApiError(Problem.unsynced);
      notifyListeners();
      return;
    }
    final key =
        '${connection.config.base}|es|${sourceUrl(local.metadata.sourceUrl)}';
    if (!connection.running.add(key)) {
      error = const ApiError(Problem.busy);
      notifyListeners();
      return;
    }
    final generation = ++_generation;
    bool current() => generation == _generation;
    void guard() {
      if (!current() || cancelling) throw const ApiError(Problem.cancelled);
    }

    busy = true;
    _batch = {};
    cancelling = false;
    batches = 0;
    error = null;
    phase = Phase.syncing;
    notifyListeners();
    ApiClient? api;
    try {
      api = await connection.client();
      guard();
      final repo = ChapterRepository(api, local);
      final body = readOnly ? null : repo.chapterBody();
      // Checkpoints are hints only. Never reuse a saved list of paragraph IDs.
      TranslationSnapshot? snapshot;
      if (remote != null) {
        try {
          snapshot = await repo.fetch(remote!);
        } on ApiError catch (e) {
          if (e.kind != Problem.missing && e.kind != Problem.sync) rethrow;
          guard();
          remote = null;
          _snapshot = null;
          syncedAt = null;
          completed = 0;
          if (readOnly && e.kind == Problem.sync) rethrow;
        }
        guard();
      }
      if (snapshot == null && readOnly) {
        final novelId = await repo.findNovel();
        guard();
        final found = novelId == null ? null : await repo.findChapter(novelId);
        guard();
        if (found == null) {
          phase = Phase.idle;
          return;
        }
        snapshot = await repo.fetch(found);
        guard();
        remote = found;
      }
      if (snapshot == null) {
        final novelId = await repo.novel();
        guard();
        final synced = await repo.sync(novelId, body!);
        guard();
        remote = synced;
        if (synced.changed) {
          completed = 0;
          _snapshot = null;
        }
        syncedAt = DateTime.now().toUtc();
        await _save();
        guard();
        snapshot = await repo.fetch(synced);
        guard();
      }
      syncedAt = DateTime.now().toUtc();
      _accept(snapshot);
      phase = Phase.synced;
      if (translate && pending > 0) {
        phase = Phase.translating;
        notifyListeners();
        await _save();
        guard();
        final chapter = remote!;
        final queue = snapshot.items
            .where(
              (p) => p.translation == null && p.local.characterCount <= 8000,
            )
            .toList();
        final blocked = snapshot.items
            .where(
              (p) => p.translation == null && p.local.characterCount > 8000,
            )
            .toList();
        for (var i = 0; i < queue.length; i += 8) {
          guard();
          final batch = queue.skip(i).take(8).toList();
          _batch = {for (final p in batch) p.local.ordinal};
          notifyListeners();
          List<RemoteParagraph> translated;
          try {
            translated = await repo.translate(chapter, snapshot.prompt, batch);
          } on ApiError catch (failure) {
            // Un POST fallido pudo confirmar parte del lote. Sólo se repite
            // la lectura, nunca el POST ambiguo sin una nueva acción manual.
            if (!current()) return;
            if (failure.transient) {
              await Future<void>.delayed(const Duration(milliseconds: 400));
            }
            if (!current()) return;
            try {
              final refreshed = await repo.fetch(chapter);
              if (!current()) return;
              _accept(refreshed);
              if (pending == 0) break;
            } on ApiError {
              // Conservamos el último recuento confirmado y el error original.
            }
            rethrow;
          }
          if (!current()) return;
          for (final item in translated) {
            snapshot.items[item.local.ordinal - 1] = item;
          }
          batches++;
          _batch = {};
          _accept(snapshot);
          await _save();
        }
        guard();
        if (blocked.isNotEmpty && pending > 0) {
          throw ApiError(
            Problem.paragraph,
            detail:
                '${blocked.length} pendientes superan 8000 caracteres (primero: ${blocked.first.local.ordinal}). No se dividieron ni enviaron al proveedor.',
          );
        }
      }
      if (pending == 0) phase = Phase.complete;
    } catch (e) {
      if (!current()) return;
      error = e is ApiError ? e : const ApiError(Problem.response);
      phase = cancelling ? Phase.paused : Phase.failed;
    } finally {
      api?.close();
      if (current()) {
        try {
          await _save();
        } on ApiError catch (e) {
          if (current()) error ??= e;
        }
      }
      connection.running.remove(key);
      if (current()) {
        busy = cancelling = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _closed = true;
    _generation++;
    extraction.removeListener(_bind);
    connection.removeListener(_bind);
    super.dispose();
  }
}
