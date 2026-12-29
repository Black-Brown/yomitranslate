import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yomitranslate_browser/core/api/api_client.dart';
import 'package:yomitranslate_browser/features/connection/connection_controller.dart';
import 'package:yomitranslate_browser/features/inpage/in_page_bar.dart';
import 'package:yomitranslate_browser/features/inpage/in_page_controller.dart';
import 'package:yomitranslate_browser/features/tabs/data/tabs_controller.dart';
import 'package:yomitranslate_browser/features/translation/translation_controller.dart';

import '../translation/translation_test.dart' show FakeServer, episode, id;

/// Página simulada con el mismo contrato que episode.js.
class FakePage {
  FakePage(this.url, this.texts);
  String url;
  List<String> texts;
  bool integrated = false;
  String mode = '';
  Object? answer;
  final blocks = <int, Map<String, dynamic>>{};
  final sent = <Map<String, dynamic>>[];
  final scripts = <String>[];

  Future<Object?> evaluate(String script) async {
    scripts.add(script);
    if (script.endsWith(',false)')) return url;
    if (script.endsWith(',true)')) {
      return jsonEncode({'url': url, 'novelTitle': '作品', 'paragraphs': texts});
    }
    if (answer != null) return answer;
    const call = '(document,location,false,';
    final json = script.substring(
      script.lastIndexOf(call) + call.length,
      script.length - 1,
    );
    final data = jsonDecode(json) as Map<String, dynamic>;
    sent.add(data);
    String reply(String status, [List<int> failed = const []]) =>
        jsonEncode({'status': status, 'failed': failed});
    if (!integrated) {
      if (data['reset'] != true) return reply('reset');
      if (data['total'] != texts.length) return reply('changed');
      integrated = true;
      blocks.clear();
    }
    final failed = <int>[];
    for (final row in data['rows'] as List) {
      final n = row['n'] as int;
      if (row['k'] == 'pending') {
        blocks.remove(n);
      } else if (texts[n - 1] != row['s']) {
        blocks.remove(n);
        failed.add(n);
      } else {
        blocks[n] = row as Map<String, dynamic>;
      }
    }
    mode = data['mode'] as String;
    return reply('ok', failed);
  }

  Iterable<int> rows(String kind) =>
      blocks.entries.where((e) => e.value['k'] == kind).map((e) => e.key);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeServer server;
  late TabsController tabs;
  InPageController page() => tabs.activeInPage;
  FakePage open({int work = 1, int count = 10, List<String>? texts}) {
    final fake = FakePage(
      episode(work),
      texts ?? List.generate(count, (i) => '本文$i'),
    );
    tabs.activeController.extraction.attach(fake.evaluate);
    tabs.activeController.handleLoadStart(fake.url);
    return fake;
  }

  Future<void> idle() => pumpEventQueue();
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'x': 'y'});
    server = FakeServer();
    tabs = TabsController(
      backend: ConnectionController(factory: server.client),
    );
  });
  tearDown(() => tabs.dispose());

  test('abrir o detectar un capítulo no traduce ni toca la página', () async {
    final web = open();
    await tabs.activeController.handleLoadStop(web.url);
    await idle();
    expect(page().extraction.candidate, isTrue);
    expect(web.sent, isEmpty);
    expect(server.paths, isEmpty);
  });

  test('progresivo: solo el lote activo figura en proceso', () async {
    final web = open(count: 20);
    server.cache.add(id(1002));
    server.wait = Completer<void>();
    final done = page().translate();
    await server.started.future;
    await idle();
    expect(web.rows('translated'), [2]);
    expect(web.rows('translating'), [1, 3, 4, 5, 6, 7, 8, 9]);
    expect(web.blocks, hasLength(9));
    server.wait!.complete();
    await done;
    await idle();
    expect(web.rows('translated'), hasLength(20));
    expect(web.blocks[20]!['t'], 'Traducción 20');
    expect(server.batches.expand((b) => b), isNot(contains(id(1002))));
    // Cada texto traducido viaja una sola vez.
    final translated = [
      for (final data in web.sent)
        for (final row in data['rows'] as List)
          if (row['k'] == 'translated') row['n'],
    ];
    expect(translated.toSet(), hasLength(20));
    expect(translated, hasLength(20));
    expect(tabs.library.entry(web.url), isNotNull);
  });

  test('modo y visibilidad no repiten textos ni solicitudes', () async {
    final web = open(texts: ['同じ', '海', '同じ']);
    server.translations.addAll({id(1001): 'uno', id(1003): '¡dos!'});
    await page().translate();
    await idle();
    expect([web.blocks[1]!['t'], web.blocks[3]!['t']], ['uno', '¡dos!']);
    expect(web.mode, 'bilingual');
    final requests = server.paths.length;
    web.sent.clear();
    page().setBilingual(false);
    await idle();
    expect(web.mode, 'translation');
    page().toggleVisible();
    await idle();
    expect(web.mode, 'off');
    page().toggleVisible();
    await idle();
    expect(web.mode, 'translation');
    expect(web.sent.every((d) => (d['rows'] as List).isEmpty), isTrue);
    expect(server.paths, hasLength(requests));
  });

  test('recargar restaura sin red; otro capítulo empieza limpio', () async {
    final web = open();
    await page().translate();
    await idle();
    final requests = server.paths.length;
    web.integrated = false;
    web.blocks.clear();
    tabs.activeController.handleLoadStart(web.url);
    await tabs.activeController.handleLoadStop(web.url);
    await idle();
    expect(web.rows('translated'), hasLength(10));
    expect(server.paths, hasLength(requests));

    final other = open(work: 2);
    await tabs.activeController.handleLoadStop(other.url);
    await idle();
    expect(page().active, isFalse);
    expect(other.sent, isEmpty);
    expect(server.paths, hasLength(requests));
  });

  test('error de lote: marca solo sus pendientes y reanuda', () async {
    final web = open(count: 20);
    server.fail = 400;
    await page().translate();
    await idle();
    expect(web.rows('translated'), [1]);
    expect(web.rows('failed'), [2, 3, 4, 5, 6, 7, 8]);
    await page().translate();
    await idle();
    expect(web.rows('translated'), hasLength(20));
    expect(
      server.batches.expand((b) => b).where((e) => e == id(1001)),
      hasLength(1),
    );
  });

  test('detener conserva lo recibido y no envía más lotes', () async {
    final web = open(count: 20);
    server.wait = Completer<void>();
    final done = page().translate();
    await server.started.future;
    page().job.cancel();
    server.wait!.complete();
    await done;
    await idle();
    expect(page().job.phase, Phase.paused);
    expect(web.rows('translated'), hasLength(8));
    expect(web.blocks, hasLength(8));
    expect(server.batches, hasLength(1));
  });

  test('contenido modificado retira traducciones antiguas', () async {
    final web = open(count: 3);
    await page().translate();
    await idle();
    web.texts = ['新しい', '本文1', '本文2'];
    server.paragraphOffset = 2000;
    server.wait = Completer<void>();
    final done = page().refresh();
    await done;
    await idle();
    expect(page().job.error?.kind, Problem.sync);
    expect(web.rows('translated'), isEmpty);
    server.wait = null;
    await page().translate();
    await idle();
    expect(web.rows('translated'), [1, 2, 3]);
  });

  test('actualizar recupera la caché con GET y reenvía los bloques', () async {
    final web = open(count: 3);
    await page().translate();
    await idle();
    server.paths.clear();
    web.sent.clear();
    await page().refresh();
    await idle();
    expect(server.paths, everyElement(startsWith('GET')));
    expect(web.sent.expand((d) => d['rows'] as List), hasLength(3));
  });

  test('respuestas manipuladas de la página no se aceptan', () async {
    for (final answer in <Object>[
      'error',
      '{',
      '{}',
      '{"status":"token","failed":[]}',
      '{"status":"ok","failed":["1"]}',
      '{"status":"ok","failed":[-1]}',
      42,
    ]) {
      tabs.addTab();
      final web = open(count: 1)..answer = answer;
      await page().translate();
      await idle();
      expect(page().message, contains('No se pudieron mostrar'));
      expect(web.sent, isEmpty);
      server.cache.clear();
      server.chapters.clear();
      server.novels.clear();
    }
  });

  test(
    'las pestañas son independientes y el token no llega a la página',
    () async {
      const token = 'token-privado-de-prueba';
      await tabs.connection.configure(ApiConfig(), token: token);
      final first = open(count: 3);
      final firstPage = page();
      server.wait = Completer<void>();
      final done = firstPage.translate();
      await server.started.future;
      tabs.addTab();
      final second = open(work: 2, count: 2);
      expect(page().active, isFalse);
      server.wait!.complete();
      await done;
      await idle();
      expect(first.rows('translated'), hasLength(3));
      expect(second.scripts, isEmpty);
      expect(first.scripts.join(), isNot(contains(token)));
      expect(first.scripts.join(), isNot(contains('Bearer')));
      expect(first.scripts.join(), isNot(contains('onrender')));
    },
  );

  test('5000 párrafos en caché: envíos acotados y sin repetir', () async {
    final web = open(count: 5000);
    server.cache.addAll([for (var i = 1; i <= 5000; i++) id(1000 + i)]);
    await page().translate();
    await idle();
    expect(web.rows('translated'), hasLength(5000));
    expect(web.sent.every((d) => (d['rows'] as List).length <= 200), isTrue);
    expect(web.sent.length, lessThan(30));
    expect(server.batches, isEmpty);
  });

  testWidgets('barra en móvil: oculta fuera de capítulos, traduce y controla', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: InPageBar(page()))),
    );
    expect(find.text('Traducir'), findsNothing);
    late FakePage web;
    await tester.runAsync(() async {
      web = open(count: 12);
      await idle();
    });
    await tester.pump();
    expect(find.text('Capítulo sin traducir'), findsOneWidget);
    expect(find.byTooltip('Ocultar traducciones'), findsNothing);
    late Future<void> done;
    await tester.runAsync(() async {
      server.wait = Completer<void>();
      done = page().translate();
      await server.started.future;
      await idle();
    });
    await tester.pump();
    expect(find.text('Traduciendo: 0/12 · 0,0 %'), findsOneWidget);
    expect(find.byTooltip('Detener traducción'), findsOneWidget);
    await tester.runAsync(() async {
      server.wait!.complete();
      await done;
      await idle();
    });
    await tester.pumpAndSettle();
    expect(find.text('Traducido: 12/12 · 100,0 %'), findsOneWidget);
    expect(find.text('Traducir'), findsNothing);
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Cambiar a solo español'));
      await idle();
    });
    await tester.pump();
    expect(web.mode, 'translation');
    expect(find.byTooltip('Cambiar a bilingüe'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Ocultar traducciones'));
      await idle();
    });
    await tester.pump();
    expect(web.mode, 'off');
    expect(find.byTooltip('Mostrar traducciones'), findsOneWidget);
  });

  test(
    'icono: densidades, adaptativo, zona segura y sin recursos de Flutter',
    () {
      const res = 'android/app/src/main/res';
      (int, int) size(String path) {
        final b = File(path).readAsBytesSync().buffer.asByteData();
        return (b.getUint32(16), b.getUint32(20));
      }

      for (final (name, scale) in [
        ('mdpi', 1.0),
        ('hdpi', 1.5),
        ('xhdpi', 2.0),
        ('xxhdpi', 3.0),
        ('xxxhdpi', 4.0),
      ]) {
        final legacy = (48 * scale).round(), layer = (108 * scale).round();
        expect(size('$res/mipmap-$name/ic_launcher.png'), (legacy, legacy));
        expect(size('$res/mipmap-$name/ic_launcher_foreground.png'), (
          layer,
          layer,
        ));
      }
      final xml = File('$res/mipmap-anydpi-v26/ic_launcher.xml')
          .readAsStringSync();
      expect(xml, contains('@color/ic_launcher_background'));
      expect(xml, contains('@mipmap/ic_launcher_foreground'));
      final manifest = File('android/app/src/main/AndroidManifest.xml')
          .readAsStringSync();
      expect(manifest, contains('android:icon="@mipmap/ic_launcher"'));
      // Tamaño del icono xxxhdpi de la plantilla de Flutter.
      expect(
        File('$res/mipmap-xxxhdpi/ic_launcher.png').lengthSync(),
        isNot(1443),
      );
    },
  );
}
