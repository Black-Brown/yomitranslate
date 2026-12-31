import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../core/api/api_client.dart';
import '../novels/chapter_repository.dart';

/// Snapshot de la API: conserva ordinales y UUID remotos, incluso base cero.
class OfflineBook {
  OfflineBook(this.base, this.novel, this.chapters);
  final String base;
  final Json novel;
  final List<Json> chapters;
  String get id => uuid(novel['id']);
  String get title => novel['title'] as String;
}

class OfflineChapter {
  OfflineChapter(
    this.base,
    this.novel,
    this.chapter,
    this.data,
    this.downloadedAt,
  );
  final String base;
  final Json novel, chapter, data;
  final DateTime downloadedAt;
  String get id => uuid(chapter['id']);
  List<Json> get paragraphs => (data['items'] as List).cast<Json>();
  String get title => chapter['title'] as String? ?? 'Capítulo';
  int get bytes => utf8.encode(jsonEncode(data)).length;
  bool get complete => paragraphs.every((p) => p['translated_text'] != null);

  void validate() {
    uuid(novel['id']);
    uuid(chapter['id']);
    if (novel['title'] is! String ||
        novel['source_url'] is! String ||
        chapter['source_url'] is! String ||
        (chapter['title'] != null && chapter['title'] is! String) ||
        data['items'] is! List) {
      throw const ApiError(Problem.sync);
    }
    final rawRows = data['items'] as List;
    if (rawRows.any((row) => row is! Map<String, dynamic>)) {
      throw const ApiError(Problem.sync);
    }
    final rows = rawRows.cast<Json>();
    if (chapter['novel_id'] != novel['id'] ||
        data['novel_id'] != novel['id'] ||
        data['chapter_id'] != id ||
        data['target_language'] != 'es' ||
        rows.isEmpty ||
        data['total_paragraphs'] != rows.length ||
        chapter['paragraph_count'] != rows.length) {
      throw const ApiError(Problem.sync);
    }
    final ids = <String>{};
    var previous = -1;
    final global = StringBuffer();
    for (final p in rows) {
      final ordinal = p['ordinal'];
      final text = p['source_text'];
      final translated = p['translated_text'];
      if (ordinal is! int ||
          ordinal <= previous ||
          text is! String ||
          text.trim().isEmpty ||
          !ids.add(uuid(p['paragraph_id'])) ||
          (translated != null &&
              (translated is! String || translated.trim().isEmpty)) ||
          p['cached'] != (translated != null) ||
          p['source_hash'] != sha256.convert(utf8.encode(text)).toString()) {
        throw const ApiError(Problem.sync);
      }
      previous = ordinal;
      global.write('$ordinal\n$text\n---\n');
    }
    if (sha256.convert(utf8.encode(global.toString())).toString() !=
        chapter['content_hash']) {
      throw const ApiError(Problem.sync);
    }
  }
}
