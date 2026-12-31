import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../offline/offline_book.dart';

enum ExportFormat { epub, pdf, txt, docx }

enum ExportMode { translated, original, bilingual }

class ExportOptions {
  const ExportOptions({
    required this.title,
    this.author = '',
    this.cover = true,
    this.toc = true,
    this.mode = ExportMode.translated,
    this.format = ExportFormat.epub,
  });
  final String title, author;
  final bool cover, toc;
  final ExportMode mode;
  final ExportFormat format;
}

class ExportFailure implements Exception {
  const ExportFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

String safeFilename(String title, ExportFormat format) {
  final cleaned = title
      .replaceAll(RegExp(r'[^\p{L}\p{N}_-]+', unicode: true), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  final truncated = String.fromCharCodes(cleaned.runes.take(64))
      .replaceAll(RegExp(r'-+$'), '');
  return '${truncated.isEmpty ? 'novela' : truncated}-seleccion.${format.name}';
}

Set<int> chapterRange(String value, int length) {
  final selected = <int>{};
  for (final part in value.split(',')) {
    final match = RegExp(r'^\s*(\d+)(?:\s*-\s*(\d+))?\s*$').firstMatch(part);
    if (match == null) {
      throw const ExportFailure('Usa posiciones como 1-3,5,8.');
    }
    final start = int.parse(match[1]!);
    final end = int.parse(match[2] ?? match[1]!);
    if (start < 1 || end < start || end > length) {
      throw const ExportFailure('El rango no pertenece al índice.');
    }
    for (var i = start; i <= end; i++) {
      selected.add(i - 1);
    }
  }
  return selected;
}

String _xml(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');
const _declaration = '<?xml version="1.0" encoding="UTF-8"?>';

Iterable<String> content(OfflineChapter chapter, ExportMode mode) sync* {
  for (final p in chapter.paragraphs) {
    if (mode != ExportMode.translated) {
      yield '${mode == ExportMode.bilingual ? 'Japonés:\n' : ''}${p['source_text']}';
    }
    if (mode != ExportMode.original) {
      final text = p['translated_text'] as String?;
      if (text == null) {
        throw ExportFailure(
          '${chapter.title}: falta la traducción del párrafo ${p['ordinal']}.',
        );
      }
      yield '${mode == ExportMode.bilingual ? 'Español:\n' : ''}$text';
    }
  }
}

Future<Uint8List> generateDocument(
  ({List<OfflineChapter> chapters, ExportOptions options, Uint8List? font})
  input,
) async {
  final chapters = input.chapters;
  final o = input.options;
  if (chapters.isEmpty || o.title.trim().isEmpty) {
    throw const ExportFailure('Selecciona capítulos e introduce un título.');
  }
  final ids = <String>{};
  var bytes = 0;
  final text = [o.title, o.author];
  for (final c in chapters) {
    c.validate();
    if (c.base != chapters.first.base ||
        c.novel['id'] != chapters.first.novel['id'] ||
        !ids.add(c.id)) {
      throw const ExportFailure(
        'La selección mezcla novelas o repite capítulos.',
      );
    }
    bytes += c.bytes;
    if (bytes > 32 * 1024 * 1024) {
      throw const ExportFailure(
        'La selección supera 32 MiB. Exporta rangos más pequeños.',
      );
    }
    text.addAll([c.title, ...content(c, o.mode)]);
  }
  if (text.any((s) => RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]').hasMatch(s))) {
    throw const ExportFailure(
      'El contenido contiene caracteres de control no exportables.',
    );
  }
  if (o.format == ExportFormat.txt) {
    return Uint8List.fromList(
      utf8.encode(
        [
          o.title,
          if (o.author.isNotEmpty) o.author,
          if (o.toc) 'Índice\n${chapters.map((c) => c.title).join('\n')}',
          for (final c in chapters)
            '${c.title}\n${'=' * 32}\n\n${content(c, o.mode).join('\n\n')}',
        ].join('\n\n'),
      ),
    );
  }
  if (o.format == ExportFormat.pdf) {
    if (input.font == null) {
      throw const ExportFailure('Falta la fuente incrustada para generar PDF.');
    }
    return _pdf(chapters, o, input.font!);
  }
  final archive = Archive();
  void add(String path, String value, {bool stored = false}) {
    final file = ArchiveFile.string(path, value);
    if (stored) file.compression = CompressionType.none;
    archive.add(file);
  }

  if (o.format == ExportFormat.epub) {
    add('mimetype', 'application/epub+zip', stored: true);
    add(
      'META-INF/container.xml',
      '$_declaration<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>',
    );
    String html(String title, String body) =>
        '$_declaration<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="${o.mode == ExportMode.original ? 'ja' : 'es'}"><head><title>${_xml(title)}</title><meta charset="utf-8"/><style>body{margin:5%;line-height:1.65}p{white-space:pre-wrap;margin:0 0 1em}h1{line-height:1.3}</style></head><body>$body</body></html>';
    if (o.cover) {
      add(
        'OEBPS/cover.xhtml',
        html(o.title, '<h1>${_xml(o.title)}</h1><p>${_xml(o.author)}</p>'),
      );
    }
    add(
      'OEBPS/nav.xhtml',
      html(
        'Índice',
        '<nav epub:type="toc" id="toc"><h1>Índice</h1><ol>${[for (var i = 0; i < chapters.length; i++) '<li><a href="c$i.xhtml">${_xml(chapters[i].title)}</a></li>'].join()}</ol></nav>',
      ),
    );
    for (final (i, c) in chapters.indexed) {
      add(
        'OEBPS/c$i.xhtml',
        html(
          c.title,
          '<h1>${_xml(c.title)}</h1>${content(c, o.mode).map((s) => '<p>${_xml(s)}</p>').join()}',
        ),
      );
    }
    final identifier =
        'urn:sha256:${sha256.convert(utf8.encode('${chapters.first.base}|${ids.join("|")}|${o.mode.name}'))}';
    final modified =
        '${DateTime.now().toUtc().toIso8601String().split('.').first}Z';
    add(
      'OEBPS/book.opf',
      '''$_declaration<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="bookid">
<metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="bookid">$identifier</dc:identifier><dc:title>${_xml(o.title)}</dc:title><dc:language>${o.mode == ExportMode.original ? 'ja' : 'es'}</dc:language>${o.mode == ExportMode.bilingual ? '<dc:language>ja</dc:language>' : ''}${o.author.isEmpty ? '' : '<dc:creator>${_xml(o.author)}</dc:creator>'}<meta property="dcterms:modified">$modified</meta></metadata>
<manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>${o.cover ? '<item id="cover" href="cover.xhtml" media-type="application/xhtml+xml"/>' : ''}${[for (var i = 0; i < chapters.length; i++) '<item id="c$i" href="c$i.xhtml" media-type="application/xhtml+xml"/>'].join()}</manifest>
<spine>${o.cover ? '<itemref idref="cover"/>' : ''}${o.toc ? '<itemref idref="nav"/>' : ''}${[for (var i = 0; i < chapters.length; i++) '<itemref idref="c$i"/>'].join()}</spine></package>''',
    );
  } else {
    add(
      '[Content_Types].xml',
      '''$_declaration<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/><Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/><Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/></Types>''',
    );
    add(
      '_rels/.rels',
      '$_declaration<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/></Relationships>',
    );
    add(
      'docProps/core.xml',
      '''$_declaration<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>${_xml(o.title)}</dc:title>${o.author.isEmpty ? '' : '<dc:creator>${_xml(o.author)}</dc:creator>'}<dc:language>${o.mode == ExportMode.original ? 'ja-JP' : 'es-ES'}</dc:language></cp:coreProperties>''',
    );
    add(
      'word/_rels/document.xml.rels',
      '$_declaration<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="styles" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>',
    );
    add(
      'word/styles.xml',
      '''$_declaration<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:eastAsia="Noto Sans JP"/><w:sz w:val="24"/><w:lang w:val="es-ES" w:eastAsia="ja-JP"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after="180" w:line="360" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults><w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:pPr><w:keepNext/><w:spacing w:before="240" w:after="180"/><w:outlineLvl w:val="0"/></w:pPr><w:rPr><w:b/><w:sz w:val="36"/></w:rPr></w:style></w:styles>''',
    );
    String paragraph(String s, {bool heading = false, bool page = false}) =>
        '<w:p><w:pPr>${heading ? '<w:pStyle w:val="Heading1"/>' : ''}${page ? '<w:pageBreakBefore/>' : ''}</w:pPr><w:r>${s.split('\n').map((line) => '<w:t xml:space="preserve">${_xml(line)}</w:t>').join('<w:br/>')}</w:r></w:p>';
    add(
      'word/document.xml',
      '''$_declaration<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>
${paragraph(o.title, heading: true)}${o.author.isEmpty ? '' : paragraph(o.author)}
${o.toc ? '${paragraph('Índice', heading: true, page: o.cover)}${chapters.map((c) => paragraph(c.title)).join()}' : ''}
${[for (final (i, c) in chapters.indexed) '${paragraph(c.title, heading: true, page: i > 0 || o.cover || o.toc)}${content(c, o.mode).map(paragraph).join()}'].join()}
<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1134" w:header="708" w:footer="708" w:gutter="0"/></w:sectPr></w:body></w:document>''',
    );
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

Future<Uint8List> _pdf(
  List<OfflineChapter> chapters,
  ExportOptions o,
  Uint8List fontBytes,
) async {
  final data = ByteData.sublistView(fontBytes);
  final parser = TtfParser(data);
  final font = pw.Font.ttf(data);
  final doc = pw.Document(
    title: o.title,
    author: o.author,
    creator: 'YomiTranslate',
  );
  // Líneas medidas con la fuente incrustada: soporta japonés sin espacios y
  // párrafos mayores que una página, sin capturas ni truncamiento.
  List<String> lines(String text, double size) {
    final result = <String>[];
    var line = '';
    var width = 0.0;
    for (final rune in text.runes) {
      if (rune == 13) continue;
      if (rune == 10) {
        result.add(line);
        line = '';
        width = 0;
        continue;
      }
      final glyph = parser.charToGlyphIndexMap[rune];
      if (glyph == null) {
        throw ExportFailure(
          'La fuente PDF no contiene U+${rune.toRadixString(16).toUpperCase()}. Usa EPUB/DOCX para este carácter.',
        );
      }
      final w = parser.glyphInfoMap[glyph]!.advanceWidth * size;
      if (width + w > PdfPageFormat.a4.width - 96 && line.isNotEmpty) {
        // Conserva palabras latinas cuando hay un espacio adecuado.
        final space = line.lastIndexOf(' ');
        if (rune < 0x3000 && space > line.length ~/ 2) {
          result.add(line.substring(0, space));
          line = line.substring(space + 1);
          width = line.runes.fold<double>(
            0,
            (v, r) =>
                v +
                parser
                        .glyphInfoMap[parser.charToGlyphIndexMap[r]]!
                        .advanceWidth *
                    size,
          );
        } else {
          result.add(line);
          line = '';
          width = 0;
        }
      }
      line += String.fromCharCode(rune);
      width += w;
    }
    result.add(line);
    return result;
  }

  final pages = <List<({String text, double size})>>[];
  var page = <({String text, double size})>[];
  var height = 0.0;
  void flush() {
    if (page.isNotEmpty) {
      pages.add(page);
      page = [];
      height = 0;
    }
  }

  void write(String text, {double size = 12}) {
    for (final line in lines(text, size)) {
      if (height + size * 1.6 > PdfPageFormat.a4.height - 120) flush();
      page.add((text: line, size: size));
      height += size * 1.6;
    }
    page.add((text: '', size: 6));
    height += 10;
  }

  write(o.title, size: 22);
  if (o.author.isNotEmpty) write(o.author, size: 14);
  if (o.cover) flush();
  if (o.toc) {
    write('Índice', size: 18);
    for (final c in chapters) {
      write(c.title);
    }
    flush();
  }
  for (final (i, c) in chapters.indexed) {
    if (i > 0 || o.cover || o.toc) flush();
    write(c.title, size: 18);
    for (final p in content(c, o.mode)) {
      write(p);
    }
  }
  flush();
  for (final (index, p) in pages.indexed) {
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(48),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            for (final line in p)
              pw.SizedBox(
                height: line.size * 1.6,
                child: pw.Text(
                  line.text,
                  style: pw.TextStyle(font: font, fontSize: line.size),
                ),
              ),
            pw.Spacer(),
            pw.Center(
              child: pw.Text(
                '${index + 1} / ${pages.length}',
                style: pw.TextStyle(font: font, fontSize: 10),
              ),
            ),
          ],
        ),
      ),
    );
  }
  return doc.save();
}
