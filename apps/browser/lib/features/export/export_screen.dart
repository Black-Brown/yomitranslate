import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../offline/offline_book.dart';
import '../offline/offline_controller.dart';
import 'export_service.dart';

class ExportScreen extends StatefulWidget {
  const ExportScreen(this.book, this.selected, this.offline, {super.key});
  final OfflineBook book;
  final Set<String> selected;
  final OfflineController offline;
  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  static const channel = MethodChannel('yomitranslate/documents');
  late final title = TextEditingController(text: widget.book.title);
  late final author = TextEditingController(
    text: widget.book.novel['author'] as String? ?? '',
  );
  ExportFormat format = ExportFormat.epub;
  ExportMode mode = ExportMode.translated;
  bool cover = true, toc = true, busy = false, cancel = false;
  String? message, path, name;
  int progress = 0, total = 0;
  @override
  void dispose() {
    title.dispose();
    author.dispose();
    cancel = true;
    super.dispose();
  }

  String get mime => switch (format) {
    ExportFormat.epub => 'application/epub+zip',
    ExportFormat.pdf => 'application/pdf',
    ExportFormat.txt => 'text/plain',
    ExportFormat.docx =>
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  };
  Future<void> generate() async {
    setState(() {
      busy = true;
      cancel = false;
      message = null;
      path = null;
      progress = 0;
    });
    try {
      final rows = widget.book.chapters
          .where((c) => widget.selected.contains(c['id']))
          .toList();
      if (rows.isEmpty) {
        throw const ExportFailure('Selecciona al menos un capítulo.');
      }
      total = rows.length;
      final missing = <String>[];
      for (final c in rows) {
        if (await widget.offline.storage.offlineChapter(
              widget.book.base,
              c['id'] as String,
            ) ==
            null) {
          missing.add(c['title'] as String? ?? c['id'] as String);
        }
      }
      if (!mounted) return;
      if (missing.isNotEmpty) {
        final yes = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Faltan capítulos locales'),
            content: SingleChildScrollView(
              child: Text(
                '${missing.join('\n')}\n\n¿Obtenerlos del servidor antes de exportar?',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Descargar'),
              ),
            ],
          ),
        );
        if (yes != true) {
          if (mounted) {
            setState(
              () =>
                  message = 'Exportación cancelada: faltan capítulos locales.',
            );
          }
          return;
        }
      }
      final chapters = <OfflineChapter>[];
      var bytes = 0;
      for (final c in rows) {
        if (cancel) {
          if (mounted) {
            setState(() => message = 'Exportación cancelada.');
          }
          return;
        }
        final chapter = await widget.offline.resolve(
          widget.book,
          c['id'] as String,
        );
        bytes += chapter.bytes;
        if (bytes > 32 * 1024 * 1024) {
          throw const ExportFailure(
            'Selección superior a 32 MiB. Exporta un rango menor.',
          );
        }
        chapters.add(chapter);
        if (mounted) setState(() => progress++);
      }
      if (cancel) {
        if (mounted) setState(() => message = 'Exportación cancelada.');
        return;
      }
      final font = format == ExportFormat.pdf
          ? (await rootBundle.load('assets/fonts/NotoSansJP-Regular.ttf'))
                .buffer
                .asUint8List()
          : null;
      final bytesOut = await compute(generateDocument, (
        chapters: chapters,
        options: ExportOptions(
          title: title.text,
          author: author.text,
          cover: cover,
          toc: toc,
          format: format,
          mode: mode,
        ),
        font: font,
      ));
      if (cancel || !mounted) {
        if (mounted) setState(() => message = 'Exportación cancelada.');
        return;
      }
      name = safeFilename(title.text, format);
      final result = await channel.invokeMethod<String>('stage', {
        'name': name,
        'bytes': Uint8List.fromList(bytesOut),
      });
      if (result == null) {
        throw const ExportFailure(
          'No se pudo preparar el archivo para guardar o compartir.',
        );
      }
      if (mounted) {
        setState(() {
          path = result;
          message =
              '$name · ${(bytesOut.length / 1024).toStringAsFixed(1)} KiB';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => message = e is ExportFailure
              ? e.message
              : e is ApiError
              ? e.toString()
              : 'No se pudo exportar. Comprueba los capítulos, la conexión o el espacio disponible.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> deliver(String method) async {
    setState(() => busy = true);
    try {
      final ok = await channel.invokeMethod<bool>(method, {
        'path': path,
        'name': name,
        'mime': mime,
      });
      if (mounted) {
        setState(
          () => message = method == 'save'
              ? (ok == true ? 'Archivo guardado.' : 'Guardado cancelado.')
              : 'Selector de compartir abierto.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => message = 'No se pudo guardar o compartir. El documento sigue disponible para reintentar.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Exportar selección')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('${widget.selected.length} capítulos · orden del índice'),
          TextField(
            controller: title,
            enabled: !busy && path == null,
            decoration: const InputDecoration(labelText: 'Título'),
          ),
          TextField(
            controller: author,
            enabled: !busy && path == null,
            decoration: const InputDecoration(labelText: 'Autor (opcional)'),
          ),
          DropdownButton<ExportFormat>(
            value: format,
            isExpanded: true,
            items: [
              for (final f in ExportFormat.values)
                DropdownMenuItem(value: f, child: Text(f.name.toUpperCase())),
            ],
            onChanged: busy || path != null
                ? null
                : (f) => setState(() => format = f!),
          ),
          DropdownButton<ExportMode>(
            value: mode,
            isExpanded: true,
            items: [
              for (final m in ExportMode.values)
                DropdownMenuItem(
                  value: m,
                  child: Text(switch (m) {
                    ExportMode.original => 'Solo japonés',
                    ExportMode.translated => 'Solo traducción',
                    ExportMode.bilingual => 'Bilingüe',
                  }),
                ),
            ],
            onChanged: busy || path != null
                ? null
                : (m) => setState(() => mode = m!),
          ),
          CheckboxListTile(
            value: cover,
            onChanged: busy || path != null || format == ExportFormat.txt
                ? null
                : (v) => setState(() => cover = v!),
            title: const Text('Portada textual'),
          ),
          CheckboxListTile(
            value: toc,
            onChanged: busy || path != null
                ? null
                : (v) => setState(() => toc = v!),
            title: const Text('Índice visible'),
          ),
          const Text(
            'Si falta una traducción, la exportación se detiene: no se omiten párrafos.',
          ),
          if (busy) ...[
            const LinearProgressIndicator(),
            Text(
              progress >= total && total > 0
                  ? 'Generando documento…'
                  : '$progress/${total == 0 ? widget.selected.length : total} capítulos preparados',
            ),
            TextButton(
              onPressed: cancel ? null : () => setState(() => cancel = true),
              child: const Text('Cancelar y descartar resultado'),
            ),
          ],
          if (message != null) Text(message!),
          if (!busy && path == null)
            FilledButton(
              onPressed: generate,
              child: const Text('Generar documento'),
            ),
          if (!busy && path != null)
            Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  onPressed: () => deliver('save'),
                  child: const Text('Guardar en dispositivo'),
                ),
                OutlinedButton(
                  onPressed: () => deliver('share'),
                  child: const Text('Compartir'),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    path = null;
                    message = null;
                    progress = 0;
                    cancel = false;
                  }),
                  child: const Text('Otra exportación'),
                ),
              ],
            ),
        ],
      ),
    ),
  );
}
