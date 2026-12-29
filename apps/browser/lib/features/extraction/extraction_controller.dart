import 'dart:async';

import 'package:flutter/foundation.dart';

import '../adapters/kakuyomu/kakuyomu_adapter.dart';
import '../adapters/site_adapter.dart';
import 'chapter.dart';

/// Una instancia por pestaña. Cada navegación invalida las respuestas previas.
class ExtractionController extends ChangeNotifier {
  ExtractionController({
    this.registry = const AdapterRegistry([KakuyomuAdapter()]),
  });
  final AdapterRegistry registry;
  Evaluate? _evaluate;
  Uri? _url;
  SiteAdapter? _adapter;
  int _generation = 0;
  bool _closed = false;
  ExtractionStatus _status = ExtractionStatus.idle;
  ExtractionStatus get status => _status;
  ChapterExtractionResult? _result;
  ChapterExtractionResult? get result => _result;
  String? _message;
  String? get message => _message;
  bool get candidate =>
      _url != null && _adapter?.classify(_url!) == PageKind.episode;
  bool get busy =>
      status == ExtractionStatus.checking ||
      status == ExtractionStatus.extracting;

  void attach(Evaluate evaluate) {
    if (!_closed) _evaluate = evaluate;
  }

  void navigate(String? raw, {bool loaded = false}) {
    if (_closed) return;
    final url = Uri.tryParse(raw ?? '');
    final adapter = registry.match(url);
    if (loaded && url == _url && (busy || status == ExtractionStatus.success)) {
      return;
    }
    _generation++;
    if (adapter == null ||
        url == null ||
        adapter.classify(url) != PageKind.episode ||
        adapter.canonical(url).toString() != _result?.metadata.sourceUrl) {
      _result = null;
    }
    _url = url;
    _adapter = adapter;
    if (!candidate) {
      _set(
        ExtractionStatus.idle,
        adapter?.hint ?? 'Esta página todavía no es compatible con la extracción de YomiTranslate.',
      );
    } else if (loaded) {
      unawaited(check());
    } else {
      _set(ExtractionStatus.idle, 'Esperando a que se cargue el capítulo.');
    }
  }

  void cancel() {
    if (_closed) return;
    _generation++;
    _set(ExtractionStatus.idle, 'Operación cancelada.');
  }

  void _set(ExtractionStatus value, [String? message]) {
    _status = value;
    _message = message;
    notifyListeners();
  }

  Future<void> check() => _run(false);
  Future<void> extract() => _run(true);

  /// Escribe en la página del capítulo extraído. Devuelve null si navegó.
  Future<PageReply?> apply(Map<String, Object?> data) async {
    final evaluate = _evaluate;
    final url = _url;
    if (_closed || !candidate || result == null || evaluate == null) {
      return null;
    }
    final generation = _generation;
    final reply = await _adapter!.apply(url!, (script) async {
      if (generation != _generation) return null;
      return evaluate(script).timeout(const Duration(seconds: 8));
    }, data);
    return generation == _generation ? reply : null;
  }

  Future<void> _run(bool read) async {
    final evaluate = _evaluate;
    if (_closed || busy || !candidate || evaluate == null) return;
    final adapter = _adapter!;
    final url = _url!;
    final generation = ++_generation;
    _set(read ? ExtractionStatus.extracting : ExtractionStatus.checking);
    Future<Object?> guarded(String script) async {
      if (generation != _generation) return null;
      return evaluate(script).timeout(const Duration(seconds: 8));
    }

    try {
      for (var attempt = 0; attempt < 5; attempt++) {
        if (attempt > 0) {
          await Future<void>.delayed(Duration(milliseconds: 200 * attempt));
        }
        if (generation != _generation) return;
        final ready = await adapter.ready(url, guarded);
        if (generation != _generation) return;
        if (!ready) continue;
        if (!read) {
          _set(ExtractionStatus.ready);
          return;
        }
        final chapter = await adapter.extract(url, guarded);
        if (generation != _generation) return;
        final previous = _result;
        _result = chapter;
        _set(
          ExtractionStatus.success,
          previous == null
              ? null
              : previous.contentHash == chapter.contentHash
              ? 'El contenido coincide con la extracción anterior.'
              : 'El contenido cambió desde la extracción anterior.',
        );
        return;
      }
      _set(
        ExtractionStatus.error,
        'El capítulo aún no está disponible o su estructura cambió.',
      );
    } catch (error) {
      if (generation != _generation) return;
      _set(
        ExtractionStatus.error,
        error is FormatException && error.source == null
            ? error.message
            : 'No se pudo leer el capítulo. Vuelve a intentarlo.',
      );
    }
  }

  @override
  void dispose() {
    _closed = true;
    _generation++;
    _evaluate = null;
    _result = null;
    super.dispose();
  }
}
