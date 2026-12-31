import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yomitranslate_browser/features/export/export_service.dart';

import 'offline_test.dart' show sample;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const title = '海 & Sol <Prueba>';
  test('rangos, selección no consecutiva y nombres seguros', () {
    expect(chapterRange('1-2,5,8', 8), {0, 1, 4, 7});
    for (final range in ['0', '9', '5-2', '1,x', '1-999999999']) {
      expect(() => chapterRange(range, 8), throwsA(isA<ExportFailure>()));
    }
    expect(
      safeFilename('../../ 海 : Sol', ExportFormat.epub),
      isNot(contains('/')),
    );
    expect(safeFilename('////', ExportFormat.pdf), 'novela-seleccion.pdf');
    expect(safeFilename('-abc-', ExportFormat.pdf), 'abc-seleccion.pdf');
    expect(safeFilename('---', ExportFormat.epub), 'novela-seleccion.epub');
  });
  for (final format in ExportFormat.values) {
    for (final mode in ExportMode.values) {
      test(
        '${format.name} ${mode.name}: Unicode y capítulos en orden',
        () async {
          final font = format == ExportFormat.pdf
              ? (await rootBundle.load('assets/fonts/NotoSansJP-Regular.ttf'))
                    .buffer
                    .asUint8List()
              : null;
          final bytes = await generateDocument((
            chapters: [sample(2), sample(5)],
            options: ExportOptions(
              title: title,
              author: 'Autora ñ',
              format: format,
              mode: mode,
            ),
            font: font,
          ));
          expect(bytes, isNotEmpty);
          if (format == ExportFormat.pdf) {
            expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
          } else {
            String text;
            if (format == ExportFormat.txt) {
              text = utf8.decode(bytes);
            } else {
              final zip = ZipDecoder().decodeBytes(bytes);
              text = zip.files
                  .where(
                    (f) =>
                        f.name.endsWith('.xhtml') ||
                        f.name == 'word/document.xml',
                  )
                  .map((f) => utf8.decode(f.content))
                  .join();
              if (format == ExportFormat.epub) {
                expect(zip.first.name, 'mimetype');
                expect(zip.first.compression, CompressionType.none);
                expect(utf8.decode(zip.first.content), 'application/epub+zip');
                final opf = utf8.decode(
                  zip.findFile('OEBPS/book.opf')!.content,
                );
                expect(opf, contains('properties="nav"'));
                expect(
                  opf.indexOf('idref="c0"'),
                  lessThan(opf.indexOf('idref="c1"')),
                );
              } else {
                expect(zip.findFile('[Content_Types].xml'), isNotNull);
                expect(zip.findFile('word/styles.xml'), isNotNull);
                final core = utf8.decode(
                  zip.findFile('docProps/core.xml')!.content,
                );
                expect(core, contains('&lt;Prueba&gt;'));
                expect(core, contains('Autora ñ'));
              }
            }
            expect(text.contains('夜  の海。'), mode != ExportMode.translated);
            expect(
              text.contains('¡El mar de noche!'),
              mode != ExportMode.original,
            );
            expect(
              text.indexOf('Capítulo 2'),
              lessThan(text.indexOf('Capítulo 5')),
            );
          }
          // Muestras sintéticas para validadores externos, nunca producción.
          final out = Platform.environment['YTB_EXPORT_VALIDATION'];
          if (out != null) {
            await File('$out/sample-${mode.name}.${format.name}')
                .writeAsBytes(bytes);
          }
        },
      );
    }
  }
  test('impide exportación incompleta o duplicada, permite originales sin traducir', () async {
    final c = sample(2, translation: null);
    await expectLater(
      generateDocument((
        chapters: [c],
        options: const ExportOptions(title: title),
        font: null,
      )),
      throwsA(
        isA<ExportFailure>().having(
          (e) => e.message,
          'message',
          contains('Capítulo 2'),
        ),
      ),
    );
    await expectLater(
      generateDocument((
        chapters: [sample(2), sample(2)],
        options: const ExportOptions(title: title),
        font: null,
      )),
      throwsA(isA<ExportFailure>()),
    );
    await expectLater(
      generateDocument((
        chapters: [sample(2)],
        options: const ExportOptions(title: title, format: ExportFormat.pdf),
        font: null,
      )),
      throwsA(isA<ExportFailure>()),
    );
    expect(
      await generateDocument((
        chapters: [c],
        options: const ExportOptions(title: title, mode: ExportMode.original),
        font: null,
      )),
      isNotEmpty,
    );
  });
  test('portada e índice visibles opcionales en EPUB', () async {
    final bytes = await generateDocument((
      chapters: [sample(2)],
      options: const ExportOptions(
        title: title,
        cover: false,
        toc: false,
        mode: ExportMode.original,
      ),
      font: null,
    ));
    final zip = ZipDecoder().decodeBytes(bytes);
    expect(zip.findFile('OEBPS/cover.xhtml'), isNull);
    final opf = utf8.decode(zip.findFile('OEBPS/book.opf')!.content);
    expect(opf, isNot(contains('id="cover"')));
    expect(opf, isNot(contains('idref="nav"')));
    expect(opf, contains('properties="nav"'));
  });
  test('PDF rechaza glifos no cubiertos por la fuente incrustada', () async {
    final font = (await rootBundle.load('assets/fonts/NotoSansJP-Regular.ttf'))
        .buffer
        .asUint8List();
    await expectLater(
      generateDocument((
        chapters: [sample(2, original: 'ᚠ')],
        options: const ExportOptions(
          title: title,
          format: ExportFormat.pdf,
          mode: ExportMode.original,
        ),
        font: font,
      )),
      throwsA(
        isA<ExportFailure>().having(
          (e) => e.message,
          'message',
          contains('U+16A0'),
        ),
      ),
    );
  });
  test('PDF pagina un párrafo largo japonés sin espacios', () async {
    final font = (await rootBundle.load('assets/fonts/NotoSansJP-Regular.ttf'))
        .buffer
        .asUint8List();
    final bytes = await generateDocument((
      chapters: [sample(2, original: '夜の海。' * 4000)],
      options: const ExportOptions(
        title: title,
        format: ExportFormat.pdf,
        mode: ExportMode.original,
      ),
      font: font,
    ));
    expect(bytes.length, greaterThan(10000));
    final out = Platform.environment['YTB_EXPORT_VALIDATION'];
    if (out != null) await File('$out/long.pdf').writeAsBytes(bytes);
  });
}
