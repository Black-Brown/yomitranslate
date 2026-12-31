import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yomitranslate_browser/core/api/api_client.dart';
import 'package:yomitranslate_browser/core/storage/sqflite_session_storage.dart';
import 'package:yomitranslate_browser/features/connection/connection_controller.dart';
import 'package:yomitranslate_browser/features/offline/offline_book.dart';
import 'package:yomitranslate_browser/features/offline/offline_controller.dart';
import 'package:yomitranslate_browser/features/offline/offline_reader.dart';
import 'package:yomitranslate_browser/features/offline/offline_screen.dart';
import 'package:yomitranslate_browser/features/library/library_controller.dart';
import 'package:yomitranslate_browser/features/reader/reader_preferences.dart';
import 'package:yomitranslate_browser/features/reader/reader_screen.dart';
import 'package:yomitranslate_browser/features/export/export_screen.dart';

String uid(int n) => '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';
final novel = {
  'id': uid(1),
  'title': '海 & Sol',
  'source_url': 'https://kakuyomu.jp/works/1',
  'target_language': 'es',
};
String hash(String text) => sha256.convert(utf8.encode(text)).toString();
OfflineChapter sample(
  int n, {
  String original = '夜  の海。',
  String? translation = '¡El mar de noche!',
}) {
  final chapter = {
    'id': uid(n),
    'novel_id': uid(1),
    'title': 'Capítulo $n',
    'source_url': 'https://kakuyomu.jp/works/1/episodes/$n',
    'chapter_number': n,
    'paragraph_count': 1,
    'content_hash': hash('0\n$original\n---\n'),
    'updated_at': '2026-12-31',
  };
  return OfflineChapter(ApiConfig.defaultUrl, novel, chapter, {
    'chapter_id': uid(n),
    'novel_id': uid(1),
    'target_language': 'es',
    'prompt_version': 'v1',
    'total_paragraphs': 1,
    'items': [
      {
        'paragraph_id': uid(n + 100),
        'ordinal': 0,
        'source_text': original,
        'source_hash': hash(original),
        'translated_text': translation,
        'cached': translation != null,
      },
    ],
  }, DateTime.now().toUtc());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SqfliteSessionStorage storage;
  late OfflineController controller;
  late Directory dir;
  late OfflineBook book;
  late Map<String, OfflineChapter> server;
  late List<String> requests;
  bool offline = false;
  Completer<void>? gate;
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    FlutterSecureStorage.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('offline');
    storage = SqfliteSessionStorage(databasePath: '${dir.path}/db');
    server = {
      for (final n in [2, 3, 4]) uid(n): sample(n),
    };
    book = OfflineBook(ApiConfig.defaultUrl, novel, [
      for (final c in server.values) c.chapter,
    ]);
    requests = [];
    offline = false;
    gate = null;
    controller = OfflineController(
      storage,
      ConnectionController(
        factory: (config, token) => ApiClient(
          config,
          client: MockClient((r) async {
            requests.add(r.url.path);
            if (offline) throw const SocketException('offline');
            await gate?.future;
            final parts = r.url.pathSegments;
            if (parts.last == 'novels') {
              return http.Response.bytes(utf8.encode(jsonEncode([novel])), 200);
            }
            if (parts[2] == 'novels') {
              return http.Response.bytes(
                utf8.encode(
                  jsonEncode(server.values.map((c) => c.chapter).toList()),
                ),
                200,
              );
            }
            final c = server[parts[3]];
            return http.Response.bytes(
              utf8.encode(
                jsonEncode(parts.last == 'translations' ? c!.data : c!.chapter),
              ),
              200,
            );
          }),
        ),
      ),
    );
    await storage.saveCatalog(book);
  });
  tearDown(() async {
    controller.dispose();
    await storage.close();
    await dir.delete(recursive: true);
  });
  test(
    'descarga novela, evita duplicados, persiste y lee bilingüe sin red',
    () async {
      await controller.download(book, {uid(2), uid(3), uid(4)});
      expect(controller.completed, 3);
      expect(requests, hasLength(6));
      await storage.close();
      offline = true;
      await controller.download(book, {uid(2), uid(3), uid(4)});
      expect(requests, hasLength(6));
      final c = await controller.resolve(book, uid(3));
      final reader = OfflineReader(c);
      expect(reader.readingChapter.paragraphs.single.sourceText, '夜  の海。');
      expect(reader.rows.single.translation, '¡El mar de noche!');
      expect(reader.completed, 1);
      reader.dispose();
      final books = await storage.offlineBooks();
      expect(
        books.single.chapters.where((c) => c['downloaded'] != null),
        hasLength(3),
      );
    },
  );
  test('error y cancelación conservan solo snapshots completos y permiten reanudar', () async {
    await controller.download(book, {uid(2)});
    offline = true;
    await controller.download(book, {uid(2), uid(3)});
    expect(controller.completed, 1);
    expect(await storage.offlineChapter(book.base, uid(3)), isNull);
    offline = false;
    gate = Completer<void>();
    final job = controller.download(book, {uid(3), uid(4)});
    await Future<void>.delayed(Duration.zero);
    controller.cancel();
    gate!.complete();
    await job;
    expect(await storage.offlineChapter(book.base, uid(4)), isNull);
    gate = null;
    await controller.download(book, {uid(2), uid(3), uid(4)});
    expect(controller.completed, 3);
  });
  test(
    'actualización por hash, validación y rollback mantienen la copia válida',
    () async {
      await controller.download(book, {uid(2)});
      requests.clear();
      await controller.download(book, {uid(2)}, update: true);
      expect(requests, hasLength(1));
      server[uid(2)] = sample(2, original: '朝', translation: 'Mañana');
      await controller.download(book, {uid(2)}, update: true);
      expect(
        (await storage.offlineChapter(
          book.base,
          uid(2),
        ))!.paragraphs.single['translated_text'],
        'Mañana',
      );
      server[uid(2)]!.data['chapter_id'] = uid(99);
      server[uid(2)]!.chapter['updated_at'] = 'new';
      await controller.download(book, {uid(2)}, update: true);
      expect(controller.completed, 0);
      expect(
        (await storage.offlineChapter(
          book.base,
          uid(2),
        ))!.paragraphs.single['translated_text'],
        'Mañana',
      );
      server[uid(2)] = sample(2, original: '新', translation: null);
      await controller.download(book, {uid(2)}, update: true);
      expect(controller.completed, 0);
      final preserved = await storage.offlineChapter(book.base, uid(2));
      expect(preserved!.paragraphs.single['source_text'], '朝');
      expect(preserved.paragraphs.single['translated_text'], 'Mañana');
    },
  );
  test('borrado local aislado, faltantes y servidor diferente', () async {
    await controller.download(book, {uid(2), uid(3)});
    await controller.remove(book, id: uid(2));
    expect(await storage.offlineChapter(book.base, uid(2)), isNull);
    expect(await storage.offlineChapter(book.base, uid(3)), isNotNull);
    expect(
      controller.books.single.chapters
          .where((c) => c['downloaded'] != null)
          .map((c) => c['id']),
      [uid(3)],
    );
    offline = true;
    await expectLater(
      controller.resolve(book, uid(4)),
      throwsA(isA<ApiError>()),
    );
    await expectLater(
      controller.resolve(
        OfflineBook('https://other.test', novel, book.chapters),
        uid(4),
      ),
      throwsA(isA<ApiError>()),
    );
    await controller.remove(book);
    expect(await storage.offlineBooks(), isEmpty);
    expect(server, hasLength(3));
  });
  test(
    'reconexión consulta metadatos y anuncia cambios sin sustituir textos',
    () async {
      await controller.catalog();
      expect(controller.remoteNovels.single['id'], uid(1));
      await controller.catalogBook(novel);
      await controller.download(book, {uid(2)});
      server[uid(2)] = sample(2, original: '朝');
      await controller.reconnect(false);
      expect(controller.online, isFalse);
      await controller.reconnect(true);
      expect(controller.changed, contains('${book.base}|${uid(2)}'));
      expect(
        (await storage.offlineChapter(
          book.base,
          uid(2),
        ))!.paragraphs.single['source_text'],
        '夜  の海。',
      );
      await controller.download(book, {uid(2)}, update: true);
      expect(controller.changed, isEmpty);
      server[uid(2)] = sample(2, original: '夜');
      await controller.reconnect(true);
      expect(controller.changed, contains('${book.base}|${uid(2)}'));
      server[uid(2)] = sample(2, original: '朝');
      await controller.reconnect(true);
      expect(controller.changed, isNot(contains('${book.base}|${uid(2)}')));
    },
  );
  test(
    'actualizar catálogo conserva descargas de capítulos retirados',
    () async {
      await controller.download(book, {uid(3)});
      server.remove(uid(3));
      final refreshed = await controller.catalogBook(novel);
      expect(refreshed!.chapters.map((c) => c['id']), [uid(2), uid(4)]);
      final stored = (await storage.offlineBooks()).single;
      final kept = stored.chapters.firstWhere((c) => c['id'] == uid(3));
      expect(kept['downloaded'], isNotNull);
      expect(await storage.offlineChapter(book.base, uid(3)), isNotNull);
      final fresh = stored.chapters.firstWhere((c) => c['id'] == uid(2));
      expect(fresh.containsKey('content_hash'), isFalse);
    },
  );
  test('migración v5 conserva biblioteca, preferencias y sesión', () async {
    await storage.writeLastUrl('https://example.org');
    await storage.saveNovel((
      url: 'https://example.org/n',
      title: 'Antes',
      author: null,
      addedAt: DateTime.now(),
    ));
    await storage.saveReaderSettings((bilingual: false, size: 24));
    await storage.close();
    final db = await databaseFactory.openDatabase('${dir.path}/db');
    await db.execute('DROP TABLE offline_content');
    await db.execute('DROP TABLE offline_catalog');
    await db.setVersion(5);
    await db.close();
    expect((await storage.readLibrary()).novels.single.title, 'Antes');
    expect(await storage.readLastUrl(), 'https://example.org');
    expect(await storage.readReaderSettings(), (bilingual: false, size: 24));
    expect(await storage.offlineBooks(), isEmpty);
    final check = await databaseFactory.openDatabase('${dir.path}/db');
    expect(await check.getVersion(), 6);
    await check.close();
  });
  testWidgets('lector offline, navegación y borrado con confirmación', (
    tester,
  ) async {
    await tester.runAsync(() => controller.download(book, {uid(2), uid(3)}));
    offline = true;
    requests.clear();
    final prefs = ReaderPreferences(null);
    final library = LibraryController(null);
    await tester.pumpWidget(
      MaterialApp(home: DownloadChapters(book, controller, prefs, library)),
    );
    await tester.tap(find.text('Capítulo 2'));
    for (var i = 0; i < 20 && find.text('夜  の海。').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(find.text('夜  の海。'), findsOneWidget);
    expect(find.text('¡El mar de noche!'), findsOneWidget);
    Finder inReader(String text) => find.descendant(
      of: find.byType(ReaderScreen),
      matching: find.text(text),
    );
    await tester.tap(find.text('Siguiente'));
    for (var i = 0; i < 20 && inReader('Capítulo 3').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(inReader('Capítulo 3'), findsOneWidget);
    await tester.tap(find.text('Anterior'));
    for (var i = 0; i < 20 && inReader('Capítulo 2').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(inReader('Capítulo 2'), findsOneWidget);
    prefs.update(bilingual: false);
    await tester.pumpAndSettle();
    expect(find.text('夜  の海。'), findsNothing);
    expect(find.text('¡El mar de noche!'), findsOneWidget);
    expect(requests, isEmpty);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Eliminar capítulo descargado').first);
    await tester.pumpAndSettle();
    expect(find.text('¿Eliminar descarga local?'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      expect(await storage.offlineChapter(book.base, uid(2)), isNotNull);
    });
    await tester.tap(find.byTooltip('Eliminar capítulo descargado').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar'));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      final missing = await tester.runAsync(
        () async => await storage.offlineChapter(book.base, uid(2)) == null,
      );
      if (missing == true) break;
    }
    expect(
      await tester.runAsync(() => storage.offlineChapter(book.base, uid(2))),
      isNull,
    );
    for (
      var i = 0;
      i < 20 && find.text('No descargado').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(find.text('No descargado'), findsNWidgets(2));
    expect(find.text('Disponible offline'), findsOneWidget);
    expect(requests, isEmpty);
    await tester.pumpWidget(const SizedBox());
    prefs.dispose();
    library.dispose();
  });
  testWidgets('la lista muestra actualización disponible tras reconectar', (
    tester,
  ) async {
    await tester.runAsync(() => controller.download(book, {uid(2)}));
    server[uid(2)] = sample(2, original: '朝');
    await tester.runAsync(() => controller.reconnect(true));
    final prefs = ReaderPreferences(null);
    final library = LibraryController(null);
    await tester.pumpWidget(
      MaterialApp(home: DownloadChapters(book, controller, prefs, library)),
    );
    expect(find.text('Actualización disponible'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    prefs.dispose();
    library.dispose();
  });
  testWidgets(
    'exportación avisa de capítulos locales faltantes sin omitirlos',
    (tester) async {
      await tester.runAsync(() => controller.download(book, {uid(2)}));
      offline = true;
      requests.clear();
      await tester.pumpWidget(
        MaterialApp(home: ExportScreen(book, {uid(2), uid(3)}, controller)),
      );
      await tester.tap(find.text('Generar documento'));
      for (
        var i = 0;
        i < 20 && find.text('Faltan capítulos locales').evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Faltan capítulos locales'), findsOneWidget);
      expect(find.textContaining('Capítulo 3'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      for (
        var i = 0;
        i < 20 &&
            find
                .text('Exportación cancelada: faltan capítulos locales.')
                .evaluate()
                .isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
      expect(
        find.text('Exportación cancelada: faltan capítulos locales.'),
        findsOneWidget,
      );
      expect(requests, isEmpty);
    },
  );
  testWidgets(
    'exportación offline invoca guardar y compartir nativos sin HTTP',
    (tester) async {
      await tester.runAsync(() => controller.download(book, {uid(2)}));
      offline = true;
      requests.clear();
      final calls = <String>[];
      const channel = MethodChannel('yomitranslate/documents');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls.add(call.method);
        if (call.method == 'stage') {
          expect((call.arguments as Map)['name'], endsWith('.epub'));
          return '/cache/document.epub';
        }
        return true;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(home: ExportScreen(book, {uid(2)}, controller)),
      );
      await tester.tap(find.text('Generar documento'));
      for (var i = 0; i < 15 && !calls.contains('stage'); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Guardar en dispositivo'));
      await tester.tap(find.text('Guardar en dispositivo'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Compartir'));
      await tester.tap(find.text('Compartir'));
      await tester.pumpAndSettle();
      expect(calls, ['stage', 'save', 'share']);
      expect(requests, isEmpty);
    },
  );
}
