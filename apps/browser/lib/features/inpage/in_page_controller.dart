import 'dart:async';

import 'package:flutter/foundation.dart';

import '../adapters/site_adapter.dart';
import '../extraction/chapter.dart';
import '../extraction/extraction_controller.dart';
import '../library/library_controller.dart';
import '../reader/reader_preferences.dart';
import '../reader/reading_paragraph.dart';
import '../translation/translation_controller.dart';

typedef _Row = ({ReadingStatus status, String? text});

/// Refleja en la página original el estado de [TranslationController].
///
/// Una instancia por pestaña. Solo envía datos hacia la página: no hay
/// handlers que el sitio pueda invocar, ni token en los mensajes.
class InPageController extends ChangeNotifier {
  InPageController(this.extraction, this.job, this.preferences, this.library) {
    extraction.addListener(_onExtraction);
    job.addListener(_onJob);
    preferences.addListener(_onPreferences);
  }
  final ExtractionController extraction;
  final TranslationController job;
  final ReaderPreferences preferences;
  final LibraryController library;

  static const _chunk = 200;
  static const _pending = (status: ReadingStatus.pending, text: null);

  /// La página muestra traducciones porque el usuario lo pidió.
  bool active = false;
  bool visible = true;
  bool working = false;
  String? message;

  ChapterExtractionResult? _chapter;
  ExtractionStatus _status = ExtractionStatus.idle;
  // Lo que la página ya tiene. Ausente equivale a pendiente; null, a desconocido.
  final _sent = <int, _Row?>{};
  String? _mode;
  bool _reset = false;
  bool _force = false;
  bool _running = false;
  bool _again = false;
  bool _closed = false;

  bool get busy => working || extraction.busy || job.busy;

  /// Acción manual: lee la página, recupera la caché y traduce lo pendiente.
  Future<void> translate() async {
    if (!await _read()) return;
    await job.run(translate: true);
  }

  /// Vuelve a leer página y caché sin solicitar traducciones nuevas.
  Future<void> refresh() async {
    if (!await _read()) return;
    for (final p in _chapter!.paragraphs) {
      _sent[p.ordinal] = null;
    }
    _update();
    await job.readAvailable(refresh: true);
  }

  Future<bool> _read() async {
    if (_closed || busy) return false;
    working = true;
    message = null;
    notifyListeners();
    await extraction.extract();
    if (_closed) return false;
    working = false;
    if (extraction.status != ExtractionStatus.success || _chapter == null) {
      message = extraction.message;
      notifyListeners();
      return false;
    }
    _activate();
    return true;
  }

  void toggleVisible() {
    visible = !visible;
    _update();
  }

  void setBilingual(bool value) => preferences.update(bilingual: value);

  void _activate() {
    if (!active) library.opened(_chapter!);
    active = visible = _force = true;
    _update();
  }

  void _onExtraction() {
    final result = extraction.result;
    if (result?.contentHash != _chapter?.contentHash ||
        result?.metadata.sourceUrl != _chapter?.metadata.sourceUrl) {
      _chapter = result;
      active = false;
      visible = true;
      message = null;
      _mode = null;
      _sent.clear();
    }
    final loaded =
        extraction.status == ExtractionStatus.ready &&
        _status != extraction.status;
    _status = extraction.status;
    // Tras recargar el mismo capítulo, la página nueva pide todo de nuevo.
    if (loaded) _force = true;
    _update();
  }

  void _onJob() {
    if (!active && job.phase == Phase.translating && _chapter != null) {
      return _activate();
    }
    _update();
  }

  void _onPreferences() => _update();

  void _update() {
    if (_closed) return;
    notifyListeners();
    unawaited(_flush());
  }

  Future<void> _flush() async {
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      do {
        _again = false;
        await _push();
      } while (_again && !_closed);
    } finally {
      _running = false;
    }
  }

  static bool _failure(ReadingStatus status) => status == ReadingStatus.failed;

  Future<void> _push() async {
    while (active &&
        !_closed &&
        (extraction.status == ExtractionStatus.ready ||
            extraction.status == ExtractionStatus.success)) {
      final chapter = _chapter!;
      final mode = !visible
          ? 'off'
          : preferences.value.bilingual
          ? 'bilingual'
          : 'translation';
      final next = <int, _Row>{};
      final rows = <Map<String, Object?>>[];
      for (final p in chapter.paragraphs) {
        final n = p.ordinal;
        final view = ReadingParagraph.from(p, job);
        final row = (status: view.status, text: view.translation);
        if (row == (_sent.containsKey(n) ? _sent[n] : _pending)) continue;
        next[n] = row;
        rows.add({
          'n': n,
          's': p.sourceText,
          'k': row.status.name,
          't':
              row.text ??
              (_failure(row.status)
                  ? 'Error · pendiente de traducir'
                  : 'Traduciendo…'),
        });
        if (rows.length == _chunk) break;
      }
      if (rows.isEmpty && mode == _mode && !_force) return;
      _force = false;
      final PageReply? reply;
      try {
        reply = await extraction.apply({
          'total': chapter.total,
          'mode': mode,
          'reset': _reset,
          'rows': rows,
        });
      } catch (_) {
        if (_closed || !identical(chapter, _chapter)) return;
        _force = true;
        message = 'No se pudieron mostrar las traducciones en la página.';
        notifyListeners();
        return;
      }
      // Navegó o cambió el capítulo: la respuesta ya no es aplicable.
      if (_closed || reply == null || !identical(chapter, _chapter)) return;
      if (reply.status == 'reset' && !_reset) {
        _sent.clear();
        _mode = null;
        _reset = true;
        continue;
      }
      _reset = false;
      if (reply.status != 'ok') {
        active = false;
        _sent.clear();
        _mode = null;
        message = 'El capítulo cambió en la página. Vuelve a traducirlo.';
        notifyListeners();
        return;
      }
      _mode = mode;
      _sent.addAll(next);
      if (reply.failed.isNotEmpty) {
        message = 'Algunos párrafos cambiaron en la página. Actualiza las traducciones.';
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _closed = true;
    extraction.removeListener(_onExtraction);
    job.removeListener(_onJob);
    preferences.removeListener(_onPreferences);
    super.dispose();
  }
}
