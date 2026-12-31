import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/api/api_client.dart';
import '../extraction/chapter.dart';
import '../novels/chapter_repository.dart';
import '../reader/reading_source.dart';
import '../translation/translation_controller.dart';
import 'offline_book.dart';

/// Adaptación solo en memoria al ordinal visual 1..N del lector existente.
/// Los ordinales remotos se conservan íntegros en SQLite.
class OfflineReader extends ChangeNotifier implements ReadingSource {
  OfflineReader(OfflineChapter value) {
    value.validate();
    readingChapter = decodeChapter((
      json: jsonEncode({
        'url': value.chapter['source_url'],
        'title': value.title,
        'novelTitle': value.novel['title'],
        'authorName': value.novel['author'],
        'paragraphs': [for (final p in value.paragraphs) p['source_text']],
      }),
      source: value.chapter['source_url'] as String,
      novel: value.novel['source_url'] as String,
    ), normalize: false);
    rows = [
      for (final (i, p) in value.paragraphs.indexed)
        (
          local: readingChapter.paragraphs[i],
          id: uuid(p['paragraph_id']),
          translation: p['translated_text'] as String?,
        ),
    ];
  }
  @override
  late final ChapterExtractionResult readingChapter;
  late final List<RemoteParagraph> rows;
  @override
  bool get busy => false;
  @override
  bool get confirmed => true;
  @override
  int get completed => rows.where((p) => p.translation != null).length;
  @override
  int get pending => rows.length - completed;
  @override
  Phase get phase => pending == 0 ? Phase.complete : Phase.synced;
  @override
  ApiError? get error => null;
  @override
  RemoteParagraph? match(ExtractedParagraph p) => rows[p.ordinal - 1];
  @override
  bool translating(int ordinal) => false;
  @override
  bool failed(int ordinal) => false;
  @override
  Future<void> readAvailable({bool refresh = false}) async {}
}
