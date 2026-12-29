import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../extraction/chapter.dart';
import '../site_adapter.dart';

class KakuyomuAdapter implements SiteAdapter {
  const KakuyomuAdapter();
  @override
  String get hint => 'Abre un capítulo de Kakuyomu para extraer su contenido.';

  @override
  PageKind classify(Uri url) {
    if (url.scheme != 'https' ||
        url.host != 'kakuyomu.jp' ||
        url.port != 443 ||
        url.userInfo.isNotEmpty) {
      return PageKind.external;
    }
    final path = url.path.replaceFirst(RegExp(r'/$'), '');
    if (path.isEmpty) return PageKind.home;
    if (path == '/search' || path.startsWith('/search/')) {
      return PageKind.search;
    }
    if (RegExp(r'^/works/[0-9]+$').hasMatch(path)) return PageKind.novel;
    if (RegExp(r'^/works/[0-9]+/episodes/[0-9]+$').hasMatch(path)) {
      return PageKind.episode;
    }
    return PageKind.other;
  }

  @override
  Uri canonical(Uri url) =>
      Uri.https(url.host, url.path.replaceFirst(RegExp(r'/$'), ''));

  static final _script = rootBundle.loadString(
    'lib/features/adapters/kakuyomu/episode.js',
  );

  Future<Object?> _read(Evaluate evaluate, bool extract) async {
    final script = await _script;
    return evaluate('$script(document,location,$extract)');
  }

  @override
  Future<PageReply?> apply(
    Uri url,
    Evaluate evaluate,
    Map<String, Object?> data,
  ) async {
    final script = await _script;
    // Los datos viajan como literal JSON; el script sólo usa textContent.
    final json = jsonEncode(data)
        .replaceAll('\u2028', r'\u2028')
        .replaceAll('\u2029', r'\u2029');
    final raw = await evaluate('$script(document,location,false,$json)');
    if (raw == null) return null;
    const invalid = FormatException('Respuesta de página no válida.');
    if (raw is! String || raw.length > 1000000 || !raw.startsWith('{')) {
      throw invalid;
    }
    final reply = jsonDecode(raw);
    if (reply is! Map ||
        !const {'ok', 'reset', 'changed'}.contains(reply['status'])) {
      throw invalid;
    }
    final failed = reply['failed'];
    if (failed is! List || failed.any((n) => n is! int || n < 1)) throw invalid;
    return (status: reply['status'] as String, failed: failed.cast<int>());
  }

  @override
  Future<bool> ready(Uri url, Evaluate evaluate) async =>
      await _read(evaluate, false) == canonical(url).toString();

  @override
  Future<ChapterExtractionResult> extract(Uri url, Evaluate evaluate) async {
    final response = await _read(evaluate, true);
    if (response == 'large') {
      throw const FormatException(
        'El capítulo supera la capacidad de memoria prevista.',
      );
    }
    if (response == 'structure') {
      throw const FormatException(
        'La estructura del capítulo no es compatible.',
      );
    }
    if (response is! String ||
        response.length > 16000000 ||
        !response.startsWith('{')) {
      throw const FormatException(
        'No se pudo leer el capítulo completo. Vuelve a intentarlo.',
      );
    }
    final source = canonical(url);
    return compute(decodeChapter, (
      json: response,
      source: source.toString(),
      novel: Uri.https(
        source.host,
        '/works/${source.pathSegments[1]}',
      ).toString(),
    ));
  }
}
