import 'dart:convert';

import 'package:crypto/crypto.dart';

String _hash(String value) => sha256.convert(utf8.encode(value)).toString();

typedef ChapterMetadata = ({
  String sourceUrl,
  String novelSourceUrl,
  String? title,
  String? novelTitle,
  String? authorName,
  DateTime extractedAt,
  int paragraphCount,
});

typedef ExtractedParagraph = ({
  String id,
  int ordinal,
  String sourceText,
  String sourceHash,
  int characterCount,
});

enum ExtractionStatus { idle, checking, ready, extracting, success, error }

final class ChapterExtractionResult {
  const ChapterExtractionResult._(
    this.metadata,
    this.paragraphs,
    this.contentHash,
  );
  final ChapterMetadata metadata;
  final List<ExtractedParagraph> paragraphs;
  final String contentHash;
  int get total => paragraphs.length;
  ExtractionStatus get status => ExtractionStatus.success;

  // Formato de intercambio del DOM; las propiedades derivadas se recalculan.
  Map<String, Object?> toPayload() => {
    'url': metadata.sourceUrl,
    'title': metadata.title,
    'novelTitle': metadata.novelTitle,
    'authorName': metadata.authorName,
    'paragraphs': [for (final p in paragraphs) p.sourceText],
  };
}

ChapterExtractionResult decodeChapter(
  ({String json, String source, String novel}) input, {
  bool normalize = true,
}) {
  final data = jsonDecode(input.json);
  const invalid = FormatException('Respuesta de capítulo no válida.');
  if (data is! Map<String, dynamic> ||
      data['url'] != input.source ||
      data.keys.any(
        (k) => !const {
          'url',
          'title',
          'novelTitle',
          'authorName',
          'paragraphs',
        }.contains(k),
      )) {
    throw invalid;
  }
  String? label(String key) {
    final value = data[key];
    if (value == null) return null;
    if (value is! String || value.length > 8192) throw invalid;
    return value.trim().isEmpty ? null : value.trim();
  }

  final rows = data['paragraphs'];
  if (rows is! List || rows.length > 50000) throw invalid;
  final paragraphs = <ExtractedParagraph>[];
  var size = 0;
  for (final raw in rows) {
    if (raw is! String || (size += raw.length) > 4000000) throw invalid;
    final text = normalize
        ? raw
              .replaceAll('\r\n', '\n')
              .replaceAll('\r', '\n')
              .replaceAll(RegExp(r'[ \t]+'), ' ')
              .trim()
        : raw;
    if (text.isEmpty) continue;
    final ordinal = paragraphs.length + 1;
    final hash = _hash(text);
    paragraphs.add((
      id: _hash('${input.source}\n$ordinal\n$hash'),
      ordinal: ordinal,
      sourceText: text,
      sourceHash: hash,
      characterCount: text.runes.length,
    ));
  }
  if (paragraphs.isEmpty) {
    throw const FormatException('El capítulo no contiene párrafos legibles.');
  }
  return ChapterExtractionResult._(
    (
      sourceUrl: input.source,
      novelSourceUrl: input.novel,
      title: label('title'),
      authorName: label('authorName'),
      novelTitle: label('novelTitle'),
      extractedAt: DateTime.now().toUtc(),
      paragraphCount: paragraphs.length,
    ),
    List.unmodifiable(paragraphs),
    _hash(paragraphs.map((p) => p.sourceHash).join()),
  );
}
