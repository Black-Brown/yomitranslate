import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yomitranslate_browser/core/api/api_client.dart';
import 'package:yomitranslate_browser/core/storage/sqflite_session_storage.dart';
import 'package:yomitranslate_browser/features/connection/connection_controller.dart';
import 'package:yomitranslate_browser/features/extraction/chapter.dart';
import 'package:yomitranslate_browser/features/novels/chapter_repository.dart';
import 'package:yomitranslate_browser/features/tabs/data/tabs_controller.dart';
import 'package:yomitranslate_browser/features/translation/translation_card.dart';
import 'package:yomitranslate_browser/features/translation/translation_controller.dart';

String id(int n) => '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';
String novel(int n) => 'https://kakuyomu.jp/works/$n';
String episode(int n) => '${novel(n)}/episodes/34';

class FakeServer {
  final novels = <Json>[];
  final chapters = <String, Json>{};
  final cache = <String>{};
  final batches = <List<String>>[];
  final paths = <String>[];
  final translations = <String, String>{};
  bool offline = false;
  Completer<void>? reading;
  int fail = 0;
  bool corrupt = false;
  int paragraphOffset = 1000;
  Completer<void>? wait;
  final started = Completer<void>();
  ApiClient client(ApiConfig config, String? token) =>
      ApiClient(config, token: token, client: MockClient(handle));
  http.Response ok(Object body) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path.substring('/api/v1/'.length);
    paths.add('${request.method} $path');
    if (offline) throw const SocketException('offline');
    if (request.method == 'GET') await reading?.future;
    final data = request.method == 'POST'
        ? jsonDecode(utf8.decode(request.bodyBytes)) as Json
        : <String, dynamic>{};
    if (path == 'novels') {
      if (request.method == 'GET') return ok(novels);
      final created = {...data, 'id': id(novels.length + 1)};
      novels.add(created);
      return ok(created);
    }
    if (path.endsWith('/chapters')) {
      if (request.method == 'GET') {
        return ok(
          chapters.values
              .where((row) => row['novel_id'] == path.split('/')[1])
              .toList(),
        );
      }
      final chapterId = id(100 + chapters.length);
      final chapter = {
        ...data,
        'id': chapterId,
        'novel_id': path.split('/')[1],
        'paragraph_count': data['paragraphs'].length,
      };
      chapters[chapterId] = chapter;
      return ok({
        'chapter': chapter,
        'was_created': true,
        'content_changed': true,
      });
    }
    final post = path == 'translations';
    final cid = post ? data['chapter_id'] : path.split('/')[1];
    final chapter = chapters[cid]!;
    final selected = post
        ? List<String>.from(data['paragraph_ids'])
        : <String>[];
    if (post) {
      expect(data['force'], false);
      expect(data['target_language'], 'es');
      expect(data['prompt_version'], 'v1');
      batches.add(selected);
      if (!started.isCompleted) started.complete();
      await wait?.future;
      if (fail != 0) {
        cache.add(selected.first);
        final code = fail;
        fail = 0;
        if (code == 408) throw TimeoutException('interrupted');
        return http.Response('partial', code);
      }
      cache.addAll(selected);
    }
    final items = <Json>[];
    for (final p in chapter['paragraphs']) {
      final pid = id((p['ordinal'] as int) + paragraphOffset);
      if (post && !selected.contains(pid)) continue;
      final cached = cache.contains(pid);
      items.add({
        'paragraph_id': pid,
        'ordinal': p['ordinal'],
        'source_text': p['source_text'],
        'source_hash': corrupt
            ? 'incorrect'
            : sha256.convert(utf8.encode(p['source_text'])).toString(),
        'translated_text': cached
            ? translations[pid] ?? 'Traducción ${p['ordinal']}'
            : null,
        'cached': cached,
      });
    }
    return ok({
      'chapter_id': cid,
      'novel_id': chapter['novel_id'],
      'target_language': 'es',
      'prompt_version': 'v1',
      (post ? 'total_requested' : 'total_paragraphs'): items.length,
      'items': items,
    });
  }
}

Future<void> extract(
  TabsController tabs, {
  int work = 1,
  int count = 10,
  List<String>? texts,
}) async {
  final page = tabs.activeController;
  final url = episode(work);
  page.extraction.attach((script) async {
    expect(script, isNot(contains('private-fixture')));
    expect(script, isNot(contains('Authorization')));
    if (script.endsWith('false)')) return url;
    return jsonEncode({
      'url': url,
      'novelTitle': '作品',
      'paragraphs': texts ?? List.generate(count, (i) => '本文$i'),
    });
  });
  page.handleLoadStart(url);
  await page.extraction.extract();
  expect(page.extraction.result, isNotNull);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeServer server;
  late TabsController tabs;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    server = FakeServer();
    tabs = TabsController(
      backend: ConnectionController(factory: server.client),
    );
  });
  tearDown(() => tabs.dispose());
  test(
    'sin acción explícita no hay red, y sin extracción no se traduce',
    () async {
      await tabs.activeTranslation.run(translate: true);
      expect(tabs.activeTranslation.error?.kind, Problem.unsynced);
      await extract(tabs);
      expect(server.paths, isEmpty);
    },
  );
  test('crea novela y capítulo, consulta caché y envía solo UUID pendientes en orden', () async {
    server.cache.add(id(1002));
    await extract(tabs, count: 19);
    final job = tabs.activeTranslation;
    await job.run(translate: false);
    expect(job.remote?.changed, isTrue);
    expect(server.novels.single['source_url'], novel(1));
    expect(server.batches, isEmpty);
    expect(job.completed, 1);
    expect(job.items[1].local.ordinal, 2);
    expect(job.items[1].local.id, isNot(job.items[1].id));
    await job.run(translate: true);
    expect(server.batches.map((b) => b.length), [8, 8, 2]);
    expect(server.batches.expand((b) => b), [
      for (var n = 1; n <= 19; n++)
        if (n != 2) id(1000 + n),
    ]);
    expect(job.phase, Phase.complete);
    await job.run(translate: true);
    expect(server.batches, hasLength(3));
    expect(server.novels, hasLength(1));
  });
  test('reutiliza novela por URL normalizada e idioma', () async {
    server.novels.addAll([
      {'source_url': novel(1), 'target_language': 'en', 'id': id(1)},
      {
        'source_url': '${novel(1)}?x=1#here',
        'target_language': 'es',
        'id': id(2),
      },
    ]);
    await extract(tabs);
    await tabs.activeTranslation.run(translate: false);
    expect(tabs.activeTranslation.remote?.novelId, id(2));
    expect(server.paths, isNot(contains('POST novels')));
  });
  for (final code in [408, 502, 200]) {
    test(
      'fallo $code con guardado parcial: reconcilia antes de reanudar',
      () async {
        await extract(tabs, count: 5);
        final job = tabs.activeTranslation;
        server.fail = code;
        await job.run(translate: true);
        expect(job.phase, Phase.failed);
        expect(job.completed, 1);
        expect(server.paths.last, endsWith('/translations'));
        await job.run(translate: true);
        expect(server.batches.last, [id(1002), id(1003), id(1004), id(1005)]);
        expect(job.pending, 0);
      },
    );
  }
  test('desajuste de contenido bloquea todos los envíos', () async {
    server.corrupt = true;
    await extract(tabs);
    await tabs.activeTranslation.run(translate: true);
    expect(tabs.activeTranslation.error?.kind, Problem.sync);
    expect(server.batches, isEmpty);
  });
  test(
    'reextracción modificada descarta UUID, traducciones y progreso anteriores',
    () async {
      await extract(tabs, texts: ['一', '二']);
      final job = tabs.activeTranslation;
      await job.run(translate: true);
      expect(job.completed, 2);
      server.paragraphOffset = 2000;
      await extract(tabs, texts: ['一', '三']);
      expect(job.remote, isNull);
      expect(job.items, isEmpty);
      expect(job.completed, 0);
      await job.run(translate: true);
      expect(server.novels, hasLength(1));
      expect(job.remote?.changed, isTrue);
      expect(server.batches.last, [id(2001), id(2002)]);
      expect(job.items.last.local.sourceText, '三');
    },
  );
  test(
    'mismo capítulo bloqueado; otra pestaña puede sincronizar otra novela',
    () async {
      await extract(tabs);
      final first = tabs.activeTranslation;
      server.wait = Completer<void>();
      final active = first.run(translate: true);
      await server.started.future;
      tabs.addTab();
      await extract(tabs);
      final second = tabs.activeTranslation;
      await second.run(translate: true);
      expect(second.error?.kind, Problem.busy);
      await extract(tabs, work: 2);
      await second.run(translate: false);
      expect(second.remote?.novelId, isNot(first.remote?.novelId));
      expect(second.remote?.chapterId, isNot(first.remote?.chapterId));
      server.wait!.complete();
      await active;
      expect(first.completed, 10);
      expect(second.completed, 0);
    },
  );
  test(
    'cierre en vuelo no inicia otro lote ni contamina el reemplazo',
    () async {
      await extract(tabs);
      server.wait = Completer<void>();
      final active = tabs.activeTranslation.run(translate: true);
      await server.started.future;
      tabs.closeTab(tabs.activeTabId);
      server.wait!.complete();
      await active;
      expect(server.batches, hasLength(1));
      expect(tabs.activeTranslation.phase, Phase.idle);
    },
  );
  test('no divide el párrafo largo y permite traducir el resto', () async {
    await extract(tabs, texts: ['夜' * 8001, '朝']);
    await tabs.activeTranslation.run(translate: true);
    expect(server.batches.single, [id(1002)]);
    expect(tabs.activeTranslation.error?.kind, Problem.paragraph);
    expect(tabs.activeTranslation.pending, 1);
  });
  test('valida tamaño UTF-8 de cuerpo, recuento y longitud antes del POST', () {
    final api = server.client(ApiConfig(), null);
    for (final rows in [
      List.filled(5001, '朝'),
      ['夜' * 20001],
      List.filled(20, '夜' * 20000),
    ]) {
      final local = decodeChapter((
        json: jsonEncode({'url': episode(1), 'paragraphs': rows}),
        source: episode(1),
        novel: novel(1),
      ));
      expect(
        ChapterRepository(api, local).chapterBody,
        throwsA(isA<ApiError>()),
      );
    }
    expect(server.paths, isEmpty);
  });
  test('SQLite desde v2: reinicio, asociación por pestaña, sin token ni traducciones', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('ytb04');
    final path = '${dir.path}/db';
    final db = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 2,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE browser_session (id INTEGER PRIMARY KEY,active_tab_id TEXT)',
          );
          await db.execute(
            'CREATE TABLE browser_tab (id TEXT PRIMARY KEY,position INTEGER,url TEXT,last_valid_url TEXT,title TEXT)',
          );
          await db.insert('browser_session', {
            'id': 1,
            'active_tab_id': 'original',
          });
          await db.insert('browser_tab', {
            'id': 'original',
            'position': 0,
            'url': episode(1),
          });
        },
      ),
    );
    await db.close();
    final storage = SqfliteSessionStorage(databasePath: path);
    final session = await storage.readSession();
    expect(session.tabs.single.url, episode(1));
    tabs.dispose();
    final c = ConnectionController(storage: storage, factory: server.client);
    await c.configure(
      ApiConfig('https://example.org/api/v1'),
      token: 'private-fixture',
    );
    tabs = TabsController(backend: c, session: session);
    await extract(tabs);
    server.fail = 502;
    await tabs.activeTranslation.run(translate: true);
    await storage.close();
    final bytes = latin1.decode(await File(path).readAsBytes());
    expect(bytes, isNot(contains('private-fixture')));
    expect(bytes, isNot(contains('Traducci')));
    tabs.dispose();
    final restored = ConnectionController(
      storage: storage,
      factory: server.client,
    );
    await restored.load();
    expect(restored.hasToken, isTrue);
    expect(restored.config.base, 'https://example.org/api/v1');
    tabs = TabsController(
      backend: restored,
      session: await storage.readSession(),
    );
    await extract(tabs);
    await storage.readProgress('original');
    expect(tabs.activeTranslation.phase, Phase.paused);
    expect(tabs.activeTranslation.completed, 1);
    await tabs.activeTranslation.run(translate: true);
    expect(server.batches[1].first, id(1002));
    expect(tabs.activeTranslation.phase, Phase.complete);
    await storage.close();
    await dir.delete(recursive: true);
  });
  testWidgets('progreso, bloqueo, cancelación y reanudación en el panel', (
    tester,
  ) async {
    await tester.runAsync(() => extract(tabs));
    final job = tabs.activeTranslation;
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: TranslationCard(job))),
    );
    server.wait = Completer<void>();
    await tester.tap(find.text('Traducir al español'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('Traducir al español'), findsNothing);
    await job.run(translate: true);
    await tester.tap(find.textContaining('Detener tras'));
    server.wait!.complete();
    await tester.pumpAndSettle();
    expect(server.batches, hasLength(1));
    expect(find.textContaining('Proceso detenido'), findsOneWidget);
    expect(find.textContaining('8 traducidos'), findsOneWidget);
    await tester.tap(find.text('Reanudar traducción'));
    await tester.pumpAndSettle();
    expect(find.text('Traducción completa'), findsOneWidget);
  });
}
