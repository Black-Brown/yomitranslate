import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../features/browser/domain/browser_state.dart';
import '../../features/tabs/domain/browser_tab.dart';
import 'session_storage.dart';
import 'backend_storage.dart';
import 'library_storage.dart';
import 'reader_storage.dart';
import 'offline_storage.dart';
import '../../features/offline/offline_book.dart';

import 'dart:convert';

import '../api/api_client.dart';

class SqfliteSessionStorage
    implements
        TabsStorage,
        BackendStorage,
        ReaderStorage,
        LibraryStorage,
        OfflineStorage {
  SqfliteSessionStorage({this._databaseFactory, this._databasePath});
  final DatabaseFactory? _databaseFactory;
  final String? _databasePath;
  Database? _database;

  Future<Database> _open() async {
    final factory = _databaseFactory ?? databaseFactory;
    final path =
        _databasePath ??
        p.join(await factory.getDatabasesPath(), 'yomitranslate_browser.db');
    return _database ??= await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 6,
        onCreate: (db, _) async {
          await _create(db);
          await _createBackend(db);
          await _createReader(db);
          await _createLibrary(db);
          await _createOffline(db);
        },
        onUpgrade: (db, old, version) async {
          if (old < 6) await _createOffline(db);
          if (old < 5) await _createLibrary(db);
          if (old < 4) await _createReader(db);
          if (old < 3) await _createBackend(db);
          if (old >= 2) return;
          final rows = await db.query('browser_session', limit: 1);
          final url = rows.isEmpty
              ? null
              : BrowserTab.validUrl(rows.first['last_url']);
          await db.execute('DROP TABLE browser_session');
          await _create(db);
          if (url != null) {
            await db.insert('browser_tab', {
              'id': 'legacy',
              'position': 0,
              'url': url,
              'last_valid_url': url,
            });
            await db.insert('browser_session', {
              'id': 1,
              'active_tab_id': 'legacy',
            });
          }
        },
      ),
    );
  }

  Future<void> _createOffline(Database db) async {
    await db.execute('''CREATE TABLE offline_catalog (
      base TEXT NOT NULL, novel_id TEXT NOT NULL, novel TEXT NOT NULL,
      chapters TEXT NOT NULL, PRIMARY KEY(base,novel_id))''');
    await db.execute('''CREATE TABLE offline_content (
      base TEXT NOT NULL, chapter_id TEXT NOT NULL, novel_id TEXT NOT NULL,
      chapter TEXT NOT NULL, data TEXT NOT NULL, downloaded INTEGER NOT NULL,
      bytes INTEGER NOT NULL, PRIMARY KEY(base,chapter_id))''');
  }

  @override
  Future<List<OfflineBook>> offlineBooks() async {
    final db = await _open();
    final catalogs = await db.query('offline_catalog');
    final contents = await db.query(
      'offline_content',
      columns: ['base', 'chapter_id', 'bytes', 'downloaded', 'chapter'],
    );
    return [
      for (final row in catalogs)
        OfflineBook(
          row['base'] as String,
          jsonDecode(row['novel'] as String) as Json,
          [
            for (final raw in jsonDecode(row['chapters'] as String) as List)
              {
                ...raw as Json,
                for (final content in contents)
                  if (content['base'] == row['base'] &&
                      content['chapter_id'] == raw['id']) ...{
                    'offline_bytes': content['bytes'],
                    'downloaded': content['downloaded'],
                    'content_hash': (jsonDecode(
                      content['chapter'] as String,
                    ) as Json)['content_hash'],
                  },
              },
          ],
        ),
    ];
  }

  @override
  Future<void> saveCatalog(OfflineBook book) async {
    final db = await _open();
    final previous = (await offlineBooks())
        .where((b) => b.base == book.base && b.id == book.id)
        .firstOrNull;
    final chapters = [
      ...book.chapters,
      if (previous != null)
        for (final c in previous.chapters)
          if (c['downloaded'] != null &&
              !book.chapters.any((n) => n['id'] == c['id']))
            c,
    ];
    await db.insert('offline_catalog', {
      'base': book.base,
      'novel_id': book.id,
      'novel': jsonEncode(book.novel),
      'chapters': jsonEncode(
        chapters
            .map(
              (c) => Map.of(c)
                ..remove('offline_bytes')
                ..remove('downloaded')
                ..remove('content_hash'),
            )
            .toList(),
      ),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<OfflineChapter?> offlineChapter(String base, String id) async {
    final db = await _open();
    return db.transaction((tx) async {
      final row = (await tx.query(
        'offline_content',
        where: 'base=? AND chapter_id=?',
        whereArgs: [base, id],
      )).firstOrNull;
      if (row == null) return null;
      final catalog = (await tx.query(
        'offline_catalog',
        where: 'base=? AND novel_id=?',
        whereArgs: [base, row['novel_id']],
      )).single;
      final value = OfflineChapter(
        base,
        jsonDecode(catalog['novel'] as String) as Json,
        jsonDecode(row['chapter'] as String) as Json,
        jsonDecode(row['data'] as String) as Json,
        DateTime.fromMillisecondsSinceEpoch(
          row['downloaded'] as int,
          isUtc: true,
        ),
      );
      value.validate();
      return value;
    });
  }

  @override
  Future<void> saveOffline(OfflineChapter chapter) async {
    chapter.validate();
    final db = await _open();
    await db.transaction((tx) async {
      if ((await tx.query(
        'offline_catalog',
        where: 'base=? AND novel_id=?',
        whereArgs: [chapter.base, chapter.novel['id']],
      )).isEmpty) {
        throw StateError('catalog');
      }
      await tx.insert('offline_content', {
        'base': chapter.base,
        'chapter_id': chapter.id,
        'novel_id': chapter.novel['id'],
        'chapter': jsonEncode(chapter.chapter),
        'data': jsonEncode(chapter.data),
        'downloaded': chapter.downloadedAt.millisecondsSinceEpoch,
        'bytes': chapter.bytes,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  @override
  Future<void> deleteOffline(
    String base,
    String novelId, {
    String? chapterId,
  }) async {
    await (await _open()).transaction((tx) async {
      await tx.delete(
        'offline_content',
        where: chapterId == null
            ? 'base=? AND novel_id=?'
            : 'base=? AND novel_id=? AND chapter_id=?',
        whereArgs: [base, novelId, ?chapterId],
      );
      if (chapterId == null) {
        await tx.delete(
          'offline_catalog',
          where: 'base=? AND novel_id=?',
          whereArgs: [base, novelId],
        );
      }
    });
  }

  Future<void> _createLibrary(Database db) async {
    await db.execute(
      'CREATE TABLE library_novel (url TEXT PRIMARY KEY NOT NULL, title TEXT, author TEXT, added_at INTEGER NOT NULL)',
    );
    await db.execute(
      '''CREATE TABLE reading_history (
      url TEXT PRIMARY KEY NOT NULL, novel_url TEXT NOT NULL, novel_title TEXT,
      title TEXT, ordinal INTEGER NOT NULL, total INTEGER NOT NULL,
      finished INTEGER NOT NULL CHECK(finished IN (0,1)), read_at INTEGER NOT NULL)''',
    );
  }

  static DateTime _utc(Object? value) =>
      DateTime.fromMillisecondsSinceEpoch(value as int, isUtc: true);

  @override
  Future<LibraryData> readLibrary() async {
    final db = await _open();
    final novels = await db.query(
      'library_novel',
      orderBy: 'added_at DESC, rowid DESC',
    );
    final history = await db.query(
      'reading_history',
      orderBy: 'read_at DESC, rowid DESC',
    );
    return (
      novels: [
        for (final row in novels)
          (
            url: row['url'] as String,
            title: row['title'] as String?,
            author: row['author'] as String?,
            addedAt: _utc(row['added_at']),
          ),
      ],
      history: [
        for (final row in history)
          (
            url: row['url'] as String,
            novelUrl: row['novel_url'] as String,
            novelTitle: row['novel_title'] as String?,
            title: row['title'] as String?,
            ordinal: row['ordinal'] as int,
            total: row['total'] as int,
            finished: row['finished'] == 1,
            readAt: _utc(row['read_at']),
          ),
      ],
    );
  }

  @override
  Future<void> saveNovel(LibraryNovel novel) async {
    await (await _open()).insert('library_novel', {
      'url': novel.url,
      'title': novel.title,
      'author': novel.author,
      'added_at': novel.addedAt.millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<void> removeNovel(String url) async {
    await (await _open()).delete(
      'library_novel',
      where: 'url=?',
      whereArgs: [url],
    );
  }

  @override
  Future<void> saveReading(ReadingEntry entry) async {
    await (await _open()).insert('reading_history', {
      'url': entry.url,
      'novel_url': entry.novelUrl,
      'novel_title': entry.novelTitle,
      'title': entry.title,
      'ordinal': entry.ordinal,
      'total': entry.total,
      'finished': entry.finished ? 1 : 0,
      'read_at': entry.readAt.millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<void> removeReading(String url) async {
    await (await _open()).delete(
      'reading_history',
      where: 'url=?',
      whereArgs: [url],
    );
  }

  @override
  Future<void> clearReading() async {
    await (await _open()).delete('reading_history');
  }

  Future<void> _createReader(Database db) => db.execute('''
    CREATE TABLE reader_settings (
      id INTEGER PRIMARY KEY CHECK(id=1),
      bilingual INTEGER NOT NULL CHECK(bilingual IN (0,1)),
      font_size INTEGER NOT NULL CHECK(font_size BETWEEN 14 AND 32)
    )''');

  @override
  Future<ReaderSettings?> readReaderSettings() async {
    final row = (await (await _open()).query(
      'reader_settings',
      limit: 1,
    )).firstOrNull;
    if (row == null) return null;
    return (bilingual: row['bilingual'] == 1, size: row['font_size'] as int);
  }

  @override
  Future<void> saveReaderSettings(ReaderSettings settings) async {
    await (await _open()).insert('reader_settings', {
      'id': 1,
      'bilingual': settings.bilingual ? 1 : 0,
      'font_size': settings.size,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> _createBackend(Database db) async {
    await db.execute(
      'CREATE TABLE api_config (id INTEGER PRIMARY KEY, base TEXT NOT NULL, seconds INTEGER NOT NULL)',
    );
    await db.execute(
      '''CREATE TABLE tab_progress (
      tab TEXT PRIMARY KEY, base TEXT NOT NULL, novel_url TEXT NOT NULL,
      chapter_url TEXT NOT NULL, local_hash TEXT NOT NULL, novel_id TEXT,
      chapter_id TEXT, synced_at INTEGER, phase TEXT NOT NULL, completed INTEGER NOT NULL)''',
    );
  }

  @override
  Future<ApiConfig> readConfig() async {
    final rows = await (await _open()).query('api_config', limit: 1);
    if (rows.isEmpty) return ApiConfig();
    return ApiConfig(
      rows.single['base'] as String,
      Duration(seconds: rows.single['seconds'] as int),
    );
  }

  @override
  Future<void> saveConfig(ApiConfig config) async {
    await (await _open()).insert('api_config', {
      'id': 1,
      'base': config.base,
      'seconds': config.timeout.inSeconds,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<Json?> readProgress(String tab) async {
    final rows = await (await _open()).query(
      'tab_progress',
      where: 'tab=?',
      whereArgs: [tab],
    );
    return rows.firstOrNull;
  }

  @override
  Future<void> saveProgress(String tab, Json values) async {
    await (await _open()).insert('tab_progress', {
      'tab': tab,
      ...values,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<void> removeProgress(String tab) async {
    await (await _open()).delete(
      'tab_progress',
      where: 'tab=?',
      whereArgs: [tab],
    );
  }

  Future<void> _create(Database db) async {
    await db.execute(
      'CREATE TABLE browser_session (id INTEGER PRIMARY KEY CHECK(id=1), active_tab_id TEXT)',
    );
    await db.execute('''CREATE TABLE browser_tab (
      id TEXT PRIMARY KEY NOT NULL, position INTEGER NOT NULL,
      url TEXT, last_valid_url TEXT, title TEXT)''');
  }

  @override
  Future<TabSession> readSession() async {
    final db = await _open();
    return db.transaction((txn) async {
      final rows = await txn.query('browser_tab', orderBy: 'position, rowid');
      final session = await txn.query('browser_session', limit: 1);
      final active = session.isEmpty ? null : session.first['active_tab_id'];
      final tabs = <BrowserTab>[];
      for (final row in rows) {
        final id = row['id'];
        if (id is! String || id.trim().isEmpty) continue;
        final url =
            BrowserTab.validUrl(row['url']) ??
            BrowserTab.validUrl(row['last_valid_url']);
        final title = row['title'];
        tabs.add(
          BrowserTab(
            id,
            tabs.length,
            BrowserState(
              currentUrl: url,
              title: url != null && title is String && title.trim().isNotEmpty
                  ? title.trim()
                  : null,
            ),
            url,
          ),
        );
      }
      return (tabs: tabs, activeId: active is String ? active : null);
    });
  }

  @override
  Future<void> saveSession(TabSession session) async {
    final db = await _open();
    final batch = db.batch()..delete('browser_tab');
    for (final tab in session.tabs) {
      final url = BrowserTab.validUrl(tab.url);
      batch.insert('browser_tab', {
        'id': tab.id,
        'position': tab.position,
        'url': url,
        'last_valid_url': BrowserTab.validUrl(tab.lastValidUrl),
        'title': url == null ? null : tab.title,
      });
    }
    batch.insert('browser_session', {
      'id': 1,
      'active_tab_id': session.activeId,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await batch.commit(noResult: true);
  }

  @override
  Future<String?> readLastUrl() async {
    final session = await readSession();
    return session.tabs
        .where((tab) => tab.id == session.activeId)
        .firstOrNull
        ?.url;
  }

  @override
  Future<void> writeLastUrl(String url) async {
    final session = await readSession();
    final tabs = session.tabs;
    final index = tabs.indexWhere((tab) => tab.id == session.activeId);
    final id = index < 0 ? 'legacy' : tabs[index].id;
    final tab = BrowserTab(
      id,
      index < 0 ? tabs.length : index,
      BrowserState(currentUrl: url),
      url,
    );
    if (index < 0) {
      tabs.add(tab);
    } else {
      tabs[index] = tab;
    }
    await saveSession((tabs: tabs, activeId: id));
  }

  @override
  Future<void> close() async {
    await _database?.close();
    _database = null;
  }
}
