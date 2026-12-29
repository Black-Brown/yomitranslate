import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yomitranslate_browser/features/adapters/kakuyomu/kakuyomu_adapter.dart';
import 'package:yomitranslate_browser/features/adapters/site_adapter.dart';
import 'package:yomitranslate_browser/features/extraction/chapter.dart';
import 'package:yomitranslate_browser/features/extraction/extraction_controller.dart';
import 'package:yomitranslate_browser/features/tabs/data/tabs_controller.dart';

const novel = 'https://kakuyomu.jp/works/12';
const episode = '$novel/episodes/34';
const adapter = KakuyomuAdapter();

String payload(List<Object?> items) =>
    jsonEncode({'url': episode, 'paragraphs': items});
ChapterExtractionResult decode(String value) =>
    decodeChapter((json: value, source: episode, novel: novel));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('distingue tipos de página y normaliza solo la identidad', () {
    for (final entry in {
      'https://kakuyomu.jp/': PageKind.home,
      'https://kakuyomu.jp/search?q=1': PageKind.search,
      'https://kakuyomu.jp/explore': PageKind.other,
      novel: PageKind.novel,
      episode: PageKind.episode,
      '$episode/?q=a#p1': PageKind.episode,
      '$episode/comments': PageKind.other,
      '$novel/episodes/abc': PageKind.other,
      'https://kakuyomu.jp.example.org/works/12/episodes/34': PageKind.external,
      'https://foo@kakuyomu.jp/works/12/episodes/34': PageKind.external,
      'http://kakuyomu.jp/': PageKind.external,
      'sin url': PageKind.external,
    }.entries) {
      expect(
        adapter.classify(Uri.parse(entry.key)),
        entry.value,
        reason: entry.key,
      );
    }
    expect(
      adapter.canonical(Uri.parse('$episode/?q=a#p1')).toString(),
      episode,
    );
    expect(
      const AdapterRegistry([adapter]).match(Uri.tryParse('https://[')),
      isNull,
    );
  });

  test('normaliza sin perder puntuación, orden, caracteres suplementarios ni repeticiones', () {
    final result = decode(payload(['　「夜！」  ', ' \r\n ', '海\r\n𠮷', '「夜！」']));
    expect(result.metadata.title, isNull);
    expect(result.metadata.paragraphCount, 3);
    expect(result.paragraphs.map((p) => p.ordinal), [1, 2, 3]);
    expect(result.paragraphs.map((p) => p.sourceText), [
      '「夜！」',
      '海\n𠮷',
      '「夜！」',
    ]);
    expect(result.paragraphs[1].characterCount, 3);
    expect(result.paragraphs.first.id, isNot(result.paragraphs.last.id));
    expect(
      result.paragraphs.first.sourceHash,
      result.paragraphs.last.sourceHash,
    );
    expect(
      decode(jsonEncode(result.toPayload())).paragraphs,
      result.paragraphs,
    );
    expect(() => result.paragraphs.clear(), throwsUnsupportedError);
  });

  test(
    'SHA-256 reproducible, sensible a orden, texto y límites de párrafo',
    () {
      final a = decode(payload(['abc', '夜']));
      expect(
        a.paragraphs.first.sourceHash,
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(a.contentHash, decode(payload(['abc', '夜'])).contentHash);
      expect(a.contentHash, isNot(decode(payload(['夜', 'abc'])).contentHash));
      expect(a.contentHash, isNot(decode(payload(['abc', '朝'])).contentHash));
      expect(a.contentHash, isNot(decode(payload(['abc夜'])).contentHash));
    },
  );

  test('rechaza respuestas vacías, tipos inesperados y capítulos ajenos', () {
    for (final raw in [
      '[]',
      '{}',
      payload([]),
      payload(['  ']),
      payload(['本文', 1]),
      jsonEncode({
        'url': episode,
        'title': false,
        'paragraphs': ['本文'],
      }),
      jsonEncode({
        'url': novel,
        'paragraphs': ['本文'],
      }),
      jsonEncode({
        'url': episode,
        'paragraphs': ['本文'],
        'extra': 'x',
      }),
    ]) {
      expect(() => decode(raw), throwsFormatException);
    }
  });

  test('el adaptador lee el asset y resuelve metadatos canónicos', () async {
    final result = await adapter.extract(Uri.parse('$episode?x=1'), (
      script,
    ) async {
      expect(script, contains('.js-episode-body'));
      expect(script, endsWith('(document,location,true)'));
      return jsonEncode({
        'url': episode,
        'title': '第一話',
        'novelTitle': '海',
        'authorName': '作家',
        'paragraphs': ['本文'],
      });
    });
    expect(result.metadata.novelSourceUrl, novel);
    expect(result.metadata.sourceUrl, episode);
    expect(result.metadata.authorName, '作家');
    expect(result.metadata.title, '第一話');
    expect(result.metadata.novelTitle, '海');
  });

  test(
    'espera el DOM, compara reextracciones y maneja JavaScript fallido',
    () async {
      final controller = ExtractionController();
      addTearDown(controller.dispose);
      var attempts = 0;
      var text = '昨日';
      controller.attach((script) async {
        if (script.endsWith('false)')) return ++attempts == 1 ? null : episode;
        return payload([text]);
      });
      controller.navigate(episode);
      await controller.check();
      expect(attempts, 2);
      expect(controller.result, isNull);
      await controller.extract();
      await controller.extract();
      expect(controller.message, contains('coincide'));
      text = '今日';
      await controller.extract();
      expect(controller.message, contains('cambió'));
      expect(controller.result!.paragraphs.single.sourceText, text);
      controller.attach((_) async => throw StateError('JS'));
      await controller.extract();
      expect(controller.status, ExtractionStatus.error);
      controller.navigate(novel);
      expect(controller.result, isNull);
      expect(controller.candidate, isFalse);
    },
  );

  for (final action in ['cambiar', 'cerrar', 'navegar', 'cancelar']) {
    test('$action durante extracción no contamina otras pestañas', () async {
      final tabs = TabsController();
      addTearDown(tabs.dispose);
      final first = tabs.activeController;
      final id = tabs.activeTabId;
      final controller = first.extraction;
      final started = Completer<void>();
      final release = Completer<String>();
      controller.attach((script) async {
        if (script.endsWith('false)')) return episode;
        started.complete();
        return release.future;
      });
      first.handleLoadStart(episode);
      final pending = controller.extract();
      await started.future;
      await controller.extract();
      tabs.addTab();
      final other = tabs.activeController.extraction;
      other.navigate('https://example.com');
      if (action == 'cerrar') tabs.closeTab(id);
      if (action == 'navegar') first.handleVisitedHistory('$novel/episodes/35');
      if (action == 'cancelar') controller.cancel();
      release.complete(payload(['本文']));
      await pending;
      expect(other.result, isNull);
      expect(other.message, contains('todavía no es compatible'));
      if (action == 'cambiar') {
        tabs.selectTab(id);
        expect(tabs.activeController.extraction.result?.total, 1);
      } else {
        expect(controller.result, isNull);
      }
    });
  }
}
