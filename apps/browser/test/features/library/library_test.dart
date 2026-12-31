import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yomitranslate_browser/core/storage/library_storage.dart';
import 'package:yomitranslate_browser/core/storage/sqflite_session_storage.dart';
import 'package:yomitranslate_browser/features/browser/presentation/browser_screen.dart';
import 'package:yomitranslate_browser/features/connection/connection_controller.dart';
import 'package:yomitranslate_browser/features/library/library_controller.dart';
import 'package:yomitranslate_browser/features/library/library_screen.dart';
import 'package:yomitranslate_browser/features/reader/reader_screen.dart';
import 'package:yomitranslate_browser/features/tabs/data/tabs_controller.dart';

import '../translation/translation_test.dart'
    show FakeServer, episode, extract, novel;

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
  Widget reader() => MaterialApp(
    home: ReaderScreen(
      job: tabs.activeTranslation,
      preferences: tabs.reader,
      library: tabs.library,
    ),
  );
  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(reader());
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }

  group('controlador', () {
    tearDown(() => tabs.dispose());
    test('historial por capítulo, reciente primero, sin duplicados', () async {
      final library = tabs.library;
      await extract(tabs, work: 1);
      final first = tabs.activeController.extraction.result!;
      expect(library.opened(first), 1);
      library.move(episode(1), 7);
      await extract(tabs, work: 2);
      library.opened(tabs.activeController.extraction.result!);
      expect(library.history.map((e) => e.url), [episode(2), episode(1)]);
      expect(library.opened(first), 7);
      expect(library.history.map((e) => e.url), [episode(1), episode(2)]);
      expect(library.latest(novel(1))?.ordinal, 7);
      expect(library.novels, isEmpty);
      expect(server.paths, isEmpty);
    });
    test('capítulo acortado limita la posición; leído se conserva', () async {
      final library = tabs.library;
      await extract(tabs, count: 10);
      library.opened(tabs.activeController.extraction.result!);
      library.move(episode(1), 99, finished: true);
      expect(library.entry(episode(1))?.ordinal, 10);
      library.move(episode(1), 9);
      expect(library.entry(episode(1))?.finished, isTrue);
      await extract(tabs, count: 4);
      expect(library.opened(tabs.activeController.extraction.result!), 4);
      expect(library.entry(episode(1))?.total, 4);
    });
    test('quitar la novela conserva su historial y viceversa', () async {
      final library = tabs.library;
      await extract(tabs);
      final chapter = tabs.activeController.extraction.result!;
      library
        ..opened(chapter)
        ..add(chapter.metadata)
        ..add(chapter.metadata);
      expect(library.novels, hasLength(1));
      library.remove(novel(1));
      expect(library.history, hasLength(1));
      library
        ..add(chapter.metadata)
        ..clearHistory();
      expect(library.saved(novel(1)), isTrue);
      expect(library.history, isEmpty);
      library.move(episode(1), 3);
      expect(library.history, isEmpty);
    });
    test(
      'un fallo de almacenamiento se señala y no pierde la sesión',
      () async {
        final broken = LibraryController(_Broken());
        addTearDown(broken.dispose);
        await broken.load();
        expect(broken.storageError, isTrue);
        await extract(tabs);
        broken.opened(tabs.activeController.extraction.result!);
        await broken.flushed;
        expect(broken.storageError, isTrue);
        expect(broken.history, hasLength(1));
      },
    );
    test('open reutiliza la pestaña y no reemplaza una página abierta', () {
      tabs.open(episode(1));
      expect(tabs.tabCount, 1);
      final first = tabs.activeTabId;
      tabs.open(episode(2));
      expect(tabs.tabCount, 2);
      tabs.open(episode(1));
      expect(tabs.tabCount, 2);
      expect(tabs.activeTabId, first);
      expect(tabs.tabs.map((t) => t.url), [episode(1), episode(2)]);
    });
  });

  testWidgets('el lector guarda la novela y retoma el párrafo visible', (
    tester,
  ) async {
    addTearDown(() => tabs.dispose());
    await tester.runAsync(() => extract(tabs, count: 200));
    await show(tester);
    await tester.tap(find.byTooltip('Añadir a la biblioteca'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Quitar de la biblioteca'), findsOneWidget);
    expect(tabs.library.saved(novel(1)), isTrue);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    final at = tabs.library.entry(episode(1))!;
    expect(at.ordinal, greaterThan(5));
    expect(at.finished, isFalse);
    await tester.pumpWidget(const SizedBox());
    await show(tester);
    expect(find.text('本文${at.ordinal - 1}').hitTestable(), findsOneWidget);
    expect(find.text('本文0'), findsNothing);
    // Se puede retroceder desde la posición recuperada.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(tabs.library.entry(episode(1))!.ordinal, lessThan(at.ordinal));
    expect(server.paths.every((p) => p.startsWith('GET')), isTrue);
  });

  testWidgets('llegar al final marca el capítulo como leído', (tester) async {
    addTearDown(() => tabs.dispose());
    await tester.runAsync(() => extract(tabs, count: 12));
    await show(tester);
    expect(tabs.library.entry(episode(1))!.finished, isFalse);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -5000));
    await tester.pumpAndSettle();
    expect(tabs.library.entry(episode(1))!.finished, isTrue);
  });

  testWidgets('biblioteca: vacía, continuar, historial y borrado confirmado', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: BrowserScreen(
          tabsController: tabs,
          version: 'test',
          webViewBuilder: (_) => const SizedBox.expand(),
        ),
      ),
    );
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Biblioteca e historial'));
    expect(find.textContaining('pulsa el marcador'), findsOneWidget);
    await tester.runAsync(() => extract(tabs));
    final chapter = tabs.activeController.extraction.result!;
    tabs.library
      ..opened(chapter)
      ..move(episode(1), 4)
      ..add(chapter.metadata);
    // Otra página ocupa la pestaña: continuar no debe reemplazarla.
    tabs.activeController.handleLoadStart('https://example.org');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Párrafo 4 de 10'), findsOneWidget);
    await tester.tap(find.text('作品'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(LibraryScreen), findsNothing);
    expect(tabs.tabs.map((t) => t.url), ['https://example.org', episode(1)]);

    await tester.tap(find.byTooltip('Opciones'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Biblioteca e historial'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Historial'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byTooltip('Quitar del historial'), findsOneWidget);
    for (final answer in ['Cancelar', 'Borrar']) {
      await tester.tap(find.byTooltip('Borrar historial'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text(answer));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(tabs.library.history, hasLength(answer == 'Cancelar' ? 1 : 0));
    }
    expect(find.textContaining('aparecerán aquí'), findsOneWidget);
    expect(tabs.library.saved(novel(1)), isTrue);
    expect(server.paths, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  test(
    'SQLite v4 a v5 conserva datos; biblioteca y posición persisten',
    () async {
      tabs.dispose();
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final dir = await Directory.systemTemp.createTemp('ytb06');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/session.db';
      // Esquema v4 real: el actual sin las tablas de YTB-06.
      final seed = SqfliteSessionStorage(databasePath: path);
      await seed.writeLastUrl('https://example.org');
      await seed.saveReaderSettings((bilingual: false, size: 24));
      await seed.close();
      final old = await databaseFactory.openDatabase(path);
      await old.execute('DROP TABLE library_novel');
      await old.execute('DROP TABLE reading_history');
      await old.execute('DROP TABLE offline_content');
      await old.execute('DROP TABLE offline_catalog');
      await old.setVersion(4);
      await old.close();

      final storage = SqfliteSessionStorage(databasePath: path);
      final first = await TabsController.restore(storage: storage);
      expect(first.reader.value, (bilingual: false, size: 24));
      expect(first.tabs.single.url, 'https://example.org');
      expect(first.library.history, isEmpty);
      await extract(first);
      final chapter = first.activeController.extraction.result!;
      first.library
        ..opened(chapter)
        ..move(episode(1), 6)
        ..add(chapter.metadata);
      final novels = first.library.novels.single;
      await first.flushed;
      first.dispose();
      await storage.close();

      final again = SqfliteSessionStorage(databasePath: path);
      final second = await TabsController.restore(storage: again);
      expect(second.library.storageError, isFalse);
      expect(second.library.novels.single.url, novels.url);
      expect(second.library.novels.single.title, '作品');
      expect(second.library.entry(episode(1))?.ordinal, 6);
      second.library
        ..remove(novel(1))
        ..forget(episode(1));
      await second.flushed;
      final data = await again.readLibrary();
      expect(data.novels, isEmpty);
      expect(data.history, isEmpty);
      second.dispose();
      await again.close();
    },
  );
}

class _Broken implements LibraryStorage {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw StateError('storage');
}
