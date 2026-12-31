import 'package:flutter/foundation.dart';

import '../../core/api/api_client.dart';
import '../../core/storage/offline_storage.dart';
import '../connection/connection_controller.dart';
import '../novels/chapter_repository.dart';
import 'offline_book.dart';

class OfflineController extends ChangeNotifier {
  OfflineController(this.storage, this.connection);
  final OfflineStorage storage;
  final ConnectionController connection;
  List<OfflineBook> books = [];
  List<Json> remoteNovels = [];
  bool busy = false, cancelled = false, _closed = false;
  int completed = 0, total = 0;
  String? message;
  bool? online;
  final changed = <String>{};
  Future<void> reconnect(bool available) async {
    online = available;
    _notify();
    if (!available || busy) return;
    busy = true;
    _notify();
    try {
      // Solo metadatos; nunca sustituir una descarga sin acción del usuario.
      for (final book in books.where((b) => b.base == connection.config.base)) {
        try {
          await _network((api) async {
            final rows = await api.get('novels/${book.id}/chapters');
            if (rows is! List) throw const ApiError(Problem.response);
            final seen = <String>{};
            for (final raw in rows) {
              final ch = object(raw);
              final id = ch['id'];
              if (id is! String) continue;
              seen.add(id);
              final local = book.chapters
                  .where((c) => c['id'] == id && c['downloaded'] != null)
                  .firstOrNull;
              if (local == null) continue;
              final key = '${book.base}|$id';
              if (local['content_hash'] != ch['content_hash']) {
                changed.add(key);
              } else {
                changed.remove(key);
              }
            }
            for (final local in book.chapters.where(
              (c) => c['downloaded'] != null,
            )) {
              final id = local['id'] as String;
              if (!seen.contains(id)) changed.remove('${book.base}|$id');
            }
          });
        } catch (_) {
          /* Un fallo en una novela no impide comprobar ni leer las demás. */
        }
      }
    } finally {
      busy = false;
      _notify();
    }
  }

  void _notify() {
    if (!_closed) notifyListeners();
  }

  Future<void> load() async {
    try {
      books = await storage.offlineBooks();
    } catch (_) {
      message = 'No se pudieron leer las descargas.';
    }
    _notify();
  }

  void cancel() {
    cancelled = true;
    _notify();
  }

  Future<T> _network<T>(Future<T> Function(ApiClient) action) async {
    final api = await connection.client();
    try {
      final result = await action(api);
      online = true;
      return result;
    } on ApiError catch (e) {
      if (e.kind == Problem.connection || e.kind == Problem.timeout) {
        online = false;
      }
      rethrow;
    } finally {
      api.close();
    }
  }

  Future<void> catalog() async {
    if (busy) return;
    busy = true;
    message = null;
    _notify();
    try {
      remoteNovels = await _network((api) async {
        final list = await api.get('novels');
        if (list is! List) throw const ApiError(Problem.response);
        return [
          for (final raw in list)
            if (object(raw)['target_language'] == 'es') object(raw),
        ];
      });
    } catch (e) {
      message = e is ApiError
          ? e.toString()
          : 'No se pudo consultar el catálogo.';
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<OfflineBook?> catalogBook(Json novel) async {
    if (busy) return null;
    busy = true;
    message = null;
    _notify();
    try {
      final base = connection.config.base;
      if (novel['title'] is! String || novel['source_url'] is! String) {
        throw const ApiError(Problem.response);
      }
      final chapters = await _network((api) async {
        final list = await api.get('novels/${uuid(novel['id'])}/chapters');
        if (list is! List) throw const ApiError(Problem.response);
        return [for (final c in list) object(c)];
      });
      for (final c in chapters) {
        uuid(c['id']);
        if (c['novel_id'] != novel['id']) throw const ApiError(Problem.sync);
      }
      // El endpoint define el orden. No se ordenan títulos lexicográficamente.
      final book = OfflineBook(base, novel, chapters);
      await storage.saveCatalog(book);
      await load();
      return book;
    } catch (e) {
      message = e is ApiError ? e.toString() : 'No se pudo guardar el índice.';
      return null;
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<OfflineChapter> resolve(
    OfflineBook book,
    String id, {
    bool update = false,
  }) async {
    final local = await storage.offlineChapter(book.base, id);
    if (local != null && !update) return local;
    if (book.base != connection.config.base) {
      throw const ApiError(
        Problem.configuration,
        detail: 'Selecciona el servidor de esta descarga en Configuración.',
      );
    }
    return _network((api) async {
      final detail = object(await api.get('chapters/${uuid(id)}'));
      if (detail['id'] != id || detail['novel_id'] != book.id) {
        throw const ApiError(Problem.sync);
      }
      if (local != null &&
          local.complete &&
          detail['content_hash'] == local.chapter['content_hash'] &&
          detail['updated_at'] == local.chapter['updated_at']) {
        changed.remove('${book.base}|$id');
        _notify();
        return local;
      }
      final data = object(
        await api.get('chapters/$id/translations?target_language=es'),
      );
      final value = OfflineChapter(
        book.base,
        book.novel,
        detail,
        data,
        DateTime.now().toUtc(),
      );
      value.validate();
      if (local != null && local.complete && !value.complete) {
        throw const ApiError(
          Problem.partial,
          detail: 'La traducción remota está incompleta. Se conserva la descarga anterior.',
        );
      }
      await storage.saveOffline(value);
      changed.remove('${book.base}|$id');
      return value;
    });
  }

  Future<void> download(
    OfflineBook book,
    Set<String> selected, {
    bool update = false,
  }) async {
    if (busy) return;
    busy = true;
    cancelled = false;
    completed = 0;
    total = selected.length;
    message = null;
    _notify();
    try {
      for (final chapter in book.chapters) {
        if (cancelled || _closed) break;
        final id = uuid(chapter['id']);
        if (!selected.contains(id)) continue;
        await resolve(book, id, update: update);
        completed++;
        _notify();
      }
      message = cancelled && completed < total
          ? 'Descarga detenida. Los capítulos guardados se conservan.'
          : completed == 1
          ? '1 capítulo guardado.'
          : '$completed capítulos guardados.';
    } catch (e) {
      message = e is ApiError
          ? e.toString()
          : 'No se pudo guardar la descarga. Comprueba el espacio disponible.';
    } finally {
      busy = false;
      await load();
    }
  }

  Future<void> remove(OfflineBook book, {String? id}) async {
    if (busy) return;
    try {
      await storage.deleteOffline(book.base, book.id, chapterId: id);
      if (id == null) {
        changed.removeWhere((key) => key.startsWith('${book.base}|'));
      } else {
        changed.remove('${book.base}|$id');
      }
      await load();
    } catch (_) {
      message = 'No se pudo eliminar la descarga.';
      _notify();
    }
  }

  @override
  void dispose() {
    _closed = true;
    cancelled = true;
    super.dispose();
  }
}
