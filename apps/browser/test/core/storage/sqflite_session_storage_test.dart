import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yomitranslate_browser/core/storage/sqflite_session_storage.dart';

String _tempDbPath(String name) => p.join(
  Directory.systemTemp.path,
  'ytb01_${name}_${DateTime.now().microsecondsSinceEpoch}.db',
);

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('devuelve null cuando no hay sesión guardada', () async {
    final storage = SqfliteSessionStorage(databasePath: _tempDbPath('empty'));
    addTearDown(storage.close);

    expect(await storage.readLastUrl(), isNull);
  });

  test('guarda y recupera la última URL, reemplazando la anterior', () async {
    final storage = SqfliteSessionStorage(databasePath: _tempDbPath('write'));
    addTearDown(storage.close);

    await storage.writeLastUrl('https://kakuyomu.jp/works/1');
    expect(await storage.readLastUrl(), 'https://kakuyomu.jp/works/1');

    await storage.writeLastUrl('https://kakuyomu.jp/works/2');
    expect(await storage.readLastUrl(), 'https://kakuyomu.jp/works/2');
  });

  test('reabre la misma base de datos y conserva la URL', () async {
    final path = _tempDbPath('reopen');
    final first = SqfliteSessionStorage(databasePath: path);
    await first.writeLastUrl('https://kakuyomu.jp/works/3');
    await first.close();

    final second = SqfliteSessionStorage(databasePath: path);
    addTearDown(second.close);
    expect(await second.readLastUrl(), 'https://kakuyomu.jp/works/3');
  });
}
