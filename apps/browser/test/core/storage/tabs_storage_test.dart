import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yomitranslate_browser/core/storage/sqflite_session_storage.dart';
import 'package:yomitranslate_browser/features/tabs/data/tabs_controller.dart';

void main() {
  late String path;
  late SqfliteSessionStorage storage;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('ytb02');
    path = p.join(dir.path, 'session.db');
    storage = SqfliteSessionStorage(databasePath: path);
    addTearDown(() async {
      await storage.close();
      await dir.delete(recursive: true);
    });
  });

  test('almacenamiento vacío y cierre de última no resucitan la URL', () async {
    final tabs = await TabsController.restore(storage: storage);
    addTearDown(tabs.dispose);
    final first = tabs.activeTabId;
    expect((await storage.readSession()).activeId, first);
    await tabs.activeController.loadAddress('example.com');
    tabs.closeTab(first);
    await tabs.flushed;
    final session = await storage.readSession();
    expect(session.tabs.single.url, isNull);
    expect(session.activeId, isNot(first));
  });
  test(
    'reabre con selección, redirección, título, orden y cierre persistidos',
    () async {
      final tabs = await TabsController.restore(storage: storage);
      final first = tabs.activeTabId;
      await tabs.activeController.loadAddress('example.com');
      tabs.addTab();
      final removed = tabs.activeTabId;
      tabs.addTab();
      final third = tabs.activeTabId;
      await tabs.activeController.loadAddress('kakuyomu.jp');
      tabs.closeTab(removed);
      tabs.selectTab(first);
      await tabs.activeController.handleLoadStop('https://example.com/final');
      tabs.activeController.handleTitleChanged('Título');
      await tabs.flushed;
      await storage.close();
      tabs.dispose();
      storage = SqfliteSessionStorage(databasePath: path);
      final restored = await TabsController.restore(storage: storage);
      addTearDown(restored.dispose);
      expect(restored.activeTabId, first);
      expect(restored.tabs.map((t) => t.id), [first, third]);
      expect(restored.tabs.first.title, 'Título');
      expect(restored.tabs.map((t) => t.url), [
        'https://example.com/final',
        'https://kakuyomu.jp',
      ]);
    },
  );
  test('actualiza una base YTB-01 con su última URL', () async {
    final db = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE browser_session(id INTEGER PRIMARY KEY,last_url TEXT NOT NULL,updated_at INTEGER NOT NULL)',
          );
          await db.insert('browser_session', {
            'id': 1,
            'last_url': 'https://kakuyomu.jp',
            'updated_at': 1,
          });
        },
      ),
    );
    await db.close();
    final session = await storage.readSession();
    expect(session.tabs.single.url, 'https://kakuyomu.jp');
    expect(session.activeId, session.tabs.single.id);
    expect(await storage.readReaderSettings(), isNull);
    await storage.saveReaderSettings((bilingual: false, size: 22));
    expect(await storage.readReaderSettings(), (bilingual: false, size: 22));
    expect(await storage.readProgress('legacy'), isNull);
  });
  test('actualiza una base YTB-02 (v2) sin perder pestañas', () async {
    final db = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 2,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE browser_session (id INTEGER PRIMARY KEY CHECK(id=1), active_tab_id TEXT)',
          );
          await db.execute(
            'CREATE TABLE browser_tab (id TEXT PRIMARY KEY NOT NULL, position INTEGER NOT NULL, url TEXT, last_valid_url TEXT, title TEXT)',
          );
          for (final (i, id) in ['a', 'b'].indexed) {
            await db.insert('browser_tab', {
              'id': id,
              'position': i,
              'url': 'https://example.com/$id',
              'title': 'Pestaña $id',
            });
          }
          await db.insert('browser_session', {'id': 1, 'active_tab_id': 'b'});
        },
      ),
    );
    await db.close();
    final session = await storage.readSession();
    expect(session.activeId, 'b');
    expect(session.tabs.map((t) => t.title), ['Pestaña a', 'Pestaña b']);
    expect((await storage.readConfig()).base, isNotEmpty);
    expect(await storage.readProgress('a'), isNull);
    await storage.saveReaderSettings((bilingual: false, size: 16));
    expect(await storage.readReaderSettings(), (bilingual: false, size: 16));
  });
  test(
    'datos inválidos aislados, respaldo válido y selección inexistente',
    () async {
      await storage.readSession();
      final db = await databaseFactory.openDatabase(path);
      await db.insert('browser_session', {'id': 1, 'active_tab_id': 'missing'});
      await db.insert('browser_tab', {
        'id': 'a',
        'url': 'file:///x',
        'position': 0,
        'last_valid_url': 'https://example.com',
      });
      await db.insert('browser_tab', {
        'id': 'b',
        'url': 'no válida',
        'position': 1,
      });
      await db.insert('browser_tab', {'id': '', 'position': 2});
      final tabs = await TabsController.restore(storage: storage);
      addTearDown(tabs.dispose);
      expect(tabs.activeTabId, 'a');
      expect(tabs.tabs.map((t) => t.url), ['https://example.com', null]);
      await tabs.activeController.loadAddress(
        'https://user:password@example.com',
      );
      await tabs.flushed;
      expect(
        (await db.query('browser_tab')).toString(),
        isNot(contains('password')),
      );
    },
  );
}
