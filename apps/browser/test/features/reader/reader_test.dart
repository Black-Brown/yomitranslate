import 'dart:async';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yomitranslate_browser/core/api/api_client.dart';
import 'package:yomitranslate_browser/core/storage/reader_storage.dart';
import 'package:yomitranslate_browser/core/storage/sqflite_session_storage.dart';
import 'package:yomitranslate_browser/features/connection/connection_controller.dart';
import 'package:yomitranslate_browser/features/extraction/extraction_panel.dart';
import 'package:yomitranslate_browser/features/reader/reader_preferences.dart';
import 'package:yomitranslate_browser/features/reader/reader_screen.dart';
import 'package:yomitranslate_browser/features/reader/reading_paragraph.dart';
import 'package:yomitranslate_browser/features/tabs/data/tabs_controller.dart';
import 'package:yomitranslate_browser/features/translation/translation_controller.dart';

import '../translation/translation_test.dart' show FakeServer, extract, id;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TabsController tabs;
  late FakeServer server;
  TranslationController job() => tabs.activeTranslation;
  const ja = '𠮷野の夜。「海！」';
  const es = '¿Qué ocurrió? ¡El océano, señor!';
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    server = FakeServer();
    tabs = TabsController(
      backend: ConnectionController(factory: server.client),
    );
    server.translations[id(1001)] = es;
  });
  tearDown(() => tabs.dispose());
  Future<void> seed({int cached = 1}) async {
    await extract(tabs, texts: [ja, '朝', ja]);
    server.cache.addAll([for (var i = 1; i <= cached; i++) id(1000 + i)]);
    await job().run(translate: false);
    tabs.addTab();
    await extract(tabs, texts: [ja, '朝', ja]);
    server.paths.clear();
  }

  Widget screen() => MaterialApp(
    theme: ThemeData.dark(),
    home: ReaderScreen(
      job: job(),
      preferences: tabs.reader,
      library: tabs.library,
    ),
  );
  // La extracción se crea en la zona real de runAsync: sus futuros sólo se
  // entregan cediendo un turno a esa zona, no con pump().
  Future<void> turn(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }

  ReadingParagraph row(int i) =>
      ReadingParagraph.from(job().extraction.result!.paragraphs[i], job());

  test(
    'recupera por GET, mantiene el orden y distingue originales repetidos',
    () async {
      await seed();
      await job().readAvailable();
      expect(server.paths, [
        'GET novels',
        'GET novels/${id(1)}/chapters',
        'GET chapters/${id(100)}/translations',
      ]);
      expect(row(0).original.sourceText, ja);
      expect(row(0).translation, es);
      expect(row(0).status, ReadingStatus.translated);
      expect(row(1).original.ordinal, 2);
      expect(row(1).status, ReadingStatus.pending);
      expect(row(2).translation, isNull);
      expect(row(2).original.id, isNot(row(0).original.id));
      await job().readAvailable();
      expect(server.paths, hasLength(3));
    },
  );
  test(
    'capítulo no registrado: lectura no crea entidades ni sube el original',
    () async {
      await extract(tabs);
      await job().readAvailable();
      expect(server.paths, ['GET novels']);
      expect(job().phase, Phase.idle);
      expect(row(0).status, ReadingStatus.pending);
    },
  );
  test(
    'texto modificado rechaza la caché antigua hasta la sincronización manual',
    () async {
      await seed(cached: 3);
      await job().readAvailable();
      final old = row(0).original;
      await extract(tabs, texts: ['新しい', '朝', ja]);
      await job().readAvailable();
      expect(job().error?.kind, Problem.sync);
      expect(row(0).translation, isNull);
      expect(server.paths.every((p) => p.startsWith('GET')), isTrue);
      server.paragraphOffset = 2000;
      await job().run(translate: false);
      expect(job().remote?.changed, isTrue);
      expect(job().match(old), isNull);
      expect(row(0).translation, isNull);
    },
  );
  test('lote parcial: error solo en pendientes del lote', () async {
    await extract(tabs, count: 10);
    server.fail = 400;
    await job().run(translate: true);
    expect(row(0).status, ReadingStatus.translated);
    expect(row(1).status, ReadingStatus.failed);
    expect(row(8).status, ReadingStatus.pending);
  });
  testWidgets('lector vacío no inicia solicitudes', (tester) async {
    await tester.pumpWidget(screen());
    expect(find.textContaining('extrae el texto'), findsOneWidget);
    expect(server.paths, isEmpty);
  });
  testWidgets(
    'acceso desde la extracción, capítulo sin traducciones y vuelta al panel',
    (tester) async {
      await tester.runAsync(() => seed(cached: 0));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExtractionButton(
              controller: job().extraction,
              job: job(),
              preferences: tabs.reader,
              library: tabs.library,
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Ver capítulo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Abrir lector'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Traducción pendiente'), findsNWidgets(3));
      await tester.tap(find.text('Ir a traducir'));
      await tester.pumpAndSettle();
      expect(find.text('Traducir al español'), findsOneWidget);
      expect(server.batches, isEmpty);
    },
  );
  testWidgets(
    'lector oscuro en móvil: carga, parcial, solo español, tamaño y original intacto',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.runAsync(() => seed());
      server.reading = Completer<void>();
      await tester.pumpWidget(screen());
      await turn(tester);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      server.reading!.complete();
      await tester.pumpAndSettle();
      expect(find.text(ja), findsNWidgets(2));
      expect(
        tester.getTopLeft(find.text(ja).first).dy,
        lessThan(tester.getTopLeft(find.text(es)).dy),
      );
      expect(find.textContaining('1/3'), findsOneWidget);
      final count = server.paths.length;
      await tester.tap(find.byTooltip('Ajustes de lectura'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Solo traducción'));
      await tester.pumpAndSettle();
      expect(find.text(ja), findsNothing);
      expect(find.text(es), findsOneWidget);
      expect(find.textContaining('Traducción pendiente'), findsNWidgets(2));
      await tester.tap(find.byTooltip('Aumentar texto'));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.text(es)).style?.fontSize, 20);
      await tester.tap(find.byTooltip('Reducir texto'));
      await tester.tap(find.text('Bilingüe'));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.text(es)).style?.fontSize, 18);
      expect(find.text(ja), findsNWidgets(2));
      expect(server.paths, hasLength(count));
      expect(row(0).original.sourceText, ja);
    },
  );
  testWidgets('error de red, relectura y capítulo completo', (tester) async {
    await tester.runAsync(() => seed(cached: 3));
    server.offline = true;
    await tester.pumpWidget(screen());
    await turn(tester);
    await tester.pumpAndSettle();
    expect(find.textContaining('Servidor no disponible'), findsOneWidget);
    expect(find.text(ja), findsNWidgets(2));
    server.offline = false;
    await tester.tap(find.byTooltip('Actualizar traducciones'));
    await turn(tester);
    await tester.pumpAndSettle();
    expect(find.textContaining('Completo · 3/3'), findsOneWidget);
    expect(find.text('Ir a traducir'), findsNothing);
    expect(server.batches, isEmpty);
  });
  testWidgets(
    'actualiza un lote activo sin lanzar otro y descarta el capítulo al navegar',
    (tester) async {
      await tester.runAsync(() => seed(cached: 0));
      server.wait = Completer<void>();
      // FakeServer usa expect al recibir el POST: debe llegar antes de pump.
      late Future<void> running;
      await tester.runAsync(() async {
        running = job().run(translate: true);
        await server.started.future;
      });
      await tester.pumpWidget(screen());
      await turn(tester);
      expect(find.text('Traduciendo…'), findsNWidgets(3));
      server.wait!.complete();
      await tester.runAsync(() => running);
      await tester.pumpAndSettle();
      expect(find.text(es), findsOneWidget);
      expect(server.batches, hasLength(1));
      job().extraction.navigate('https://example.org');
      await tester.pumpAndSettle();
      expect(find.text(es), findsNothing);
      expect(find.textContaining('extrae el texto'), findsOneWidget);
    },
  );
  testWidgets(
    '5000 párrafos: construcción diferida y anclaje al cambiar de modo',
    (tester) async {
      await tester.runAsync(() => extract(tabs, count: 5000));
      await tester.pumpWidget(screen());
      await turn(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('本文').evaluate().length, lessThan(40));
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -1600));
      await tester.pumpAndSettle();
      final first = tester
          .widgetList<Text>(find.textContaining('本文').hitTestable())
          .first
          .data!;
      expect(first, isNot('本文0'));
      tabs.reader.update(bilingual: false);
      await tester.pumpAndSettle();
      tabs.reader.update(bilingual: true, size: 24);
      await tester.pumpAndSettle();
      expect(find.text(first), findsOneWidget);
      expect(find.text('本文0'), findsNothing);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 300));
      await tester.pumpAndSettle();
      tabs.reader.update(size: 18);
      await tester.pumpAndSettle();
      expect(find.textContaining('本文').evaluate().length, lessThan(40));
      expect(server.paths, ['GET novels']);
    },
  );
  test(
    'preferencias: valores por defecto, límites y fallo de almacenamiento',
    () async {
      final store = _MemoryReader();
      final prefs = ReaderPreferences(store);
      addTearDown(prefs.dispose);
      await prefs.load();
      expect(prefs.value, (bilingual: true, size: 18));
      prefs.update(size: 100, bilingual: false);
      await prefs.flushed;
      expect(prefs.value, (bilingual: false, size: 32));
      expect(store.saved, prefs.value);
      store.value = (bilingual: false, size: 24);
      final loaded = ReaderPreferences(store);
      addTearDown(loaded.dispose);
      await loaded.load();
      expect(loaded.value, (bilingual: false, size: 24));
      final broken = ReaderPreferences(_ThrowingReader());
      addTearDown(broken.dispose);
      await broken.load();
      expect(broken.storageError, isTrue);
      broken.update(size: 20);
      await broken.flushed;
      expect(broken.value.size, 20);
    },
  );
  test('SQLite v3 a v4: conserva pestañas, servidor y progreso; recupera preferencias', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('ytb05');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/session.db';
    final old = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE browser_session (id INTEGER PRIMARY KEY CHECK(id=1), active_tab_id TEXT)',
          );
          await db.execute(
            'CREATE TABLE browser_tab (id TEXT PRIMARY KEY NOT NULL, position INTEGER NOT NULL, url TEXT, last_valid_url TEXT, title TEXT)',
          );
          await db.execute(
            'CREATE TABLE api_config (id INTEGER PRIMARY KEY, base TEXT NOT NULL, seconds INTEGER NOT NULL)',
          );
          await db.execute(
            '''CREATE TABLE tab_progress (
              tab TEXT PRIMARY KEY, base TEXT NOT NULL, novel_url TEXT NOT NULL,
              chapter_url TEXT NOT NULL, local_hash TEXT NOT NULL, novel_id TEXT,
              chapter_id TEXT, synced_at INTEGER, phase TEXT NOT NULL, completed INTEGER NOT NULL)''',
          );
        },
      ),
    );
    await old.insert('browser_session', {'id': 1, 'active_tab_id': 'a'});
    await old.insert('browser_tab', {
      'id': 'a',
      'position': 0,
      'last_valid_url': 'https://example.org',
      'title': 'Anterior',
    });
    await old.insert('api_config', {
      'id': 1,
      'base': 'https://example.org/api/v1',
      'seconds': 75,
    });
    await old.insert('tab_progress', {
      'tab': 'a',
      'base': 'https://example.org/api/v1',
      'novel_url': 'https://example.org/n',
      'chapter_url': 'https://example.org/n/1',
      'local_hash': 'abc',
      'novel_id': id(1),
      'chapter_id': id(2),
      'synced_at': 99,
      'phase': 'paused',
      'completed': 8,
    });
    await old.close();
    final storage = SqfliteSessionStorage(databasePath: path);
    final session = await storage.readSession();
    expect(session.tabs.single.title, 'Anterior');
    expect((await storage.readConfig()).timeout.inSeconds, 75);
    expect((await storage.readProgress('a'))!['completed'], 8);
    expect(await storage.readReaderSettings(), isNull);
    await storage.saveReaderSettings((bilingual: false, size: 24));
    await storage.close();

    final tabs = await TabsController.restore(storage: storage);
    expect(tabs.reader.value, (bilingual: false, size: 24));
    expect(tabs.tabs.single.url, 'https://example.org');
    tabs.reader.update(bilingual: true, size: 28);
    await tabs.flushed;
    tabs.dispose();
    await storage.close();
    final again = SqfliteSessionStorage(databasePath: path);
    expect(await again.readReaderSettings(), (bilingual: true, size: 28));
    expect((await again.readConfig()).base, 'https://example.org/api/v1');
    expect((await again.readProgress('a'))!['chapter_id'], id(2));
    expect((await again.readSession()).tabs.single.title, 'Anterior');
    await again.close();
  });
}

class _MemoryReader implements ReaderStorage {
  ReaderSettings? value;
  ReaderSettings? get saved => value;
  @override
  Future<ReaderSettings?> readReaderSettings() async => value;
  @override
  Future<void> saveReaderSettings(ReaderSettings settings) async =>
      value = settings;
}

class _ThrowingReader implements ReaderStorage {
  @override
  Future<ReaderSettings?> readReaderSettings() async =>
      throw StateError('storage');
  @override
  Future<void> saveReaderSettings(ReaderSettings settings) async =>
      throw StateError('storage');
}
