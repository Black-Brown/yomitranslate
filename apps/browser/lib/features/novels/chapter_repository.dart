import '../../core/api/api_client.dart';
import '../extraction/chapter.dart';

typedef RemoteChapter = ({String novelId, String chapterId, bool changed});
typedef RemoteParagraph = ({
  ExtractedParagraph local,
  String id,
  String? translation,
});
typedef TranslationSnapshot = ({String prompt, List<RemoteParagraph> items});

String uuid(Object? value) {
  if (value is! String ||
      !RegExp(
        r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$',
        caseSensitive: false,
      ).hasMatch(value)) {
    throw const ApiError(Problem.response);
  }
  return value;
}

String sourceUrl(String raw) {
  final uri = Uri.tryParse(raw);
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.scheme != 'https' ||
      uri.userInfo.isNotEmpty) {
    throw const ApiError(Problem.sync);
  }
  return '${uri.origin}${uri.path}';
}

class ChapterRepository {
  ChapterRepository(this.api, this.local);
  final ApiClient api;
  final ChapterExtractionResult local;
  String get novelUrl => sourceUrl(local.metadata.novelSourceUrl);
  String get chapterUrl => sourceUrl(local.metadata.sourceUrl);

  Json chapterBody() {
    if (local.total > 5000 || local.total == 0) {
      throw const ApiError(
        Problem.paragraph,
        detail: 'El servidor admite de 1 a 5000 párrafos por capítulo.',
      );
    }
    if (novelUrl.runes.length > 2000 ||
        chapterUrl.runes.length > 2000 ||
        (local.metadata.title?.runes.length ?? 0) > 500 ||
        (local.metadata.novelTitle?.runes.length ?? 0) > 500) {
      throw const ApiError(
        Problem.badRequest,
        detail: 'Título o dirección demasiado largos para el servidor.',
      );
    }
    for (final p in local.paragraphs) {
      if (p.characterCount > 20000 ||
          p.sourceText.trim().isEmpty ||
          p.sourceText.contains('\u0000')) {
        throw ApiError(
          Problem.paragraph,
          detail:
              'No se puede guardar el párrafo ${p.ordinal}. Máximo: 20 000 caracteres.',
        );
      }
    }
    final body = {
      'source_url': chapterUrl,
      'title': local.metadata.title,
      'paragraphs': [
        for (final p in local.paragraphs)
          {'ordinal': p.ordinal, 'source_text': p.sourceText},
      ],
    };
    ApiClient.encode(body);
    return body;
  }

  Future<String?> findNovel() async {
    final list = await api.get('novels');
    if (list is! List) throw const ApiError(Problem.response);
    for (final entry in list) {
      final row = object(entry);
      if (row['target_language'] != 'es') continue;
      final raw = row['source_url'];
      if (raw is! String) throw const ApiError(Problem.response);
      final uri = Uri.tryParse(raw);
      if (uri != null &&
          uri.scheme == 'https' &&
          uri.hasAuthority &&
          uri.userInfo.isEmpty &&
          '${uri.origin}${uri.path}' == novelUrl) {
        return uuid(row['id']);
      }
    }
    return null;
  }

  Future<RemoteChapter?> findChapter(String novelId) async {
    final list = await api.get('novels/${uuid(novelId)}/chapters');
    if (list is! List) throw const ApiError(Problem.response);
    for (final entry in list) {
      final row = object(entry);
      if (row['novel_id'] != novelId) throw const ApiError(Problem.sync);
      if (row['source_url'] == chapterUrl) {
        return (novelId: novelId, chapterId: uuid(row['id']), changed: false);
      }
    }
    return null;
  }

  Future<String> novel() async {
    final existing = await findNovel();
    if (existing != null) return existing;
    final created = object(
      await api.post('novels', {
        'title':
            local.metadata.novelTitle ?? Uri.parse(novelUrl).pathSegments.last,
        'source_language': 'ja',
        'target_language': 'es',
        'source_url': novelUrl,
      }),
    );
    if (created['source_url'] != novelUrl ||
        created['target_language'] != 'es') {
      throw const ApiError(Problem.sync);
    }
    return uuid(created['id']);
  }

  Future<RemoteChapter> sync(String novelId, Json body) async {
    final response = object(
      await api.post('novels/${uuid(novelId)}/chapters', body),
    );
    final chapter = object(response['chapter']);
    if (chapter['source_url'] != chapterUrl ||
        chapter['novel_id'] != novelId ||
        chapter['paragraph_count'] != local.total ||
        response['content_changed'] is! bool) {
      throw const ApiError(Problem.sync);
    }
    return (
      novelId: novelId,
      chapterId: uuid(chapter['id']),
      changed: response['content_changed'] as bool,
    );
  }

  TranslationSnapshot _parse(
    RemoteChapter remote,
    Json data,
    List<RemoteParagraph>? batch,
  ) {
    final rows = data['items'];
    final prompt = data['prompt_version'];
    final count = batch?.length ?? local.total;
    if (data['chapter_id'] != remote.chapterId ||
        data['novel_id'] != remote.novelId ||
        data['target_language'] != 'es' ||
        prompt is! String ||
        prompt.isEmpty ||
        rows is! List ||
        rows.length != count ||
        data[batch == null ? 'total_paragraphs' : 'total_requested'] != count) {
      throw const ApiError(Problem.sync);
    }
    final mapped = <RemoteParagraph>[];
    final ids = <String>{};
    for (final (index, row) in rows.indexed) {
      final item = object(row);
      final p = batch == null ? local.paragraphs[index] : batch[index].local;
      final id = uuid(item['paragraph_id']);
      if (!ids.add(id) ||
          (batch != null && id != batch[index].id) ||
          item['ordinal'] != p.ordinal ||
          item['source_text'] != p.sourceText ||
          item['source_hash'] != p.sourceHash) {
        throw const ApiError(Problem.sync);
      }
      final text = item['translated_text'];
      if (item['cached'] is! bool ||
          (text != null && text is! String) ||
          item['cached'] != (text != null)) {
        throw const ApiError(Problem.response);
      }
      if (text is String && text.trim().isEmpty) {
        throw const ApiError(Problem.partial);
      }
      mapped.add((local: p, id: id, translation: text as String?));
    }
    return (prompt: prompt, items: mapped);
  }

  Future<TranslationSnapshot> fetch(RemoteChapter remote) async {
    final data = object(
      await api.get(
        'chapters/${uuid(remote.chapterId)}/translations?target_language=es',
      ),
    );
    return _parse(remote, data, null);
  }

  Future<List<RemoteParagraph>> translate(
    RemoteChapter remote,
    String prompt,
    List<RemoteParagraph> batch,
  ) async {
    if (batch.isEmpty ||
        batch.length > 1000 ||
        batch.map((p) => p.id).toSet().length != batch.length ||
        batch.any(
          (p) => p.local.characterCount > 8000 || p.translation != null,
        )) {
      throw const ApiError(Problem.paragraph);
    }
    final data = object(
      await api.post('translations', {
        'chapter_id': remote.chapterId,
        'paragraph_ids': [for (final item in batch) uuid(item.id)],
        'target_language': 'es',
        'prompt_version': prompt,
        'force': false,
      }),
    );
    final result = _parse(remote, data, batch);
    if (result.prompt != prompt ||
        result.items.any((p) => p.translation == null)) {
      throw const ApiError(Problem.partial);
    }
    return result.items;
  }
}
