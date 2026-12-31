import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show RenderSliverList;

import '../extraction/chapter.dart';
import '../library/library_controller.dart';
import '../translation/translation_controller.dart';
import 'reader_preferences.dart';
import 'reading_paragraph.dart';
import 'reading_source.dart';

class ReaderScreen extends StatefulWidget {
  const ReaderScreen({
    super.key,
    required this.job,
    required this.preferences,
    required this.library,
    this.offlineNavigation,
  });
  final Widget? offlineNavigation;
  final LibraryController library;
  final ReadingSource job;
  final ReaderPreferences preferences;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  late final chapter = widget.job.readingChapter;
  int _first = 1;
  @override
  void initState() {
    super.initState();
    final local = chapter;
    if (local != null) _first = widget.library.opened(local);
    // Leer la caché una vez al entrar, nunca al reconstruir o cambiar de modo.
    if (chapter != null) unawaited(widget.job.readAvailable());
  }

  @override
  Widget build(BuildContext context) {
    final job = widget.job;
    final prefs = widget.preferences;
    final local = chapter;
    return ListenableBuilder(
      listenable: job,
      builder: (context, _) {
        final current = job.readingChapter;
        if (local == null ||
            current?.metadata.sourceUrl != local.metadata.sourceUrl ||
            current?.contentHash != local.contentHash) {
          return Scaffold(
            appBar: AppBar(title: const Text('Lector')),
            body: const Center(
              child: Text('Vuelve al capítulo y extrae el texto para leerlo.'),
            ),
          );
        }
        final meta = local.metadata;
        final theme = Theme.of(context);
        final status = switch (job.phase) {
          Phase.syncing => 'Consultando…',
          Phase.translating => 'Traduciendo',
          Phase.paused => 'En pausa',
          Phase.failed => 'Error',
          Phase.idle => 'Sin sincronizar',
          Phase.synced => 'Sincronizado',
          Phase.complete => 'Completo',
        };
        return Scaffold(
          appBar: AppBar(
            titleSpacing: 0,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (meta.novelTitle != null)
                  Text(
                    meta.novelTitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                Text(
                  meta.title ?? 'Capítulo',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium,
                ),
              ],
            ),
            actions: [
              ListenableBuilder(
                listenable: widget.library,
                builder: (_, _) {
                  final saved = widget.library.saved(meta.novelSourceUrl);
                  return IconButton(
                    tooltip: saved
                        ? 'Quitar de la biblioteca'
                        : 'Añadir a la biblioteca',
                    onPressed: () => saved
                        ? widget.library.remove(meta.novelSourceUrl)
                        : widget.library.add(meta),
                    icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border),
                  );
                },
              ),
              IconButton(
                tooltip: 'Actualizar traducciones',
                onPressed: job.busy || widget.offlineNavigation != null
                    ? null
                    : () => job.readAvailable(refresh: true),
                icon: const Icon(Icons.refresh),
              ),
              IconButton(
                tooltip: 'Ajustes de lectura',
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  useSafeArea: true,
                  isScrollControlled: true,
                  showDragHandle: true,
                  builder: (_) => _Settings(prefs),
                ),
                icon: const Icon(Icons.text_fields),
              ),
            ],
          ),
          bottomNavigationBar: widget.offlineNavigation,
          body: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'JA → ES · ${widget.offlineNavigation != null ? 'Offline' : status}${job.confirmed ? ' · ${job.completed}/${local.total}' : ''}',
                          style: theme.textTheme.labelMedium,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (widget.offlineNavigation == null &&
                          !job.busy &&
                          (!job.confirmed || job.pending > 0))
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Ir a traducir'),
                        ),
                    ],
                  ),
                ),
                if (job.error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    child: Text(
                      job.error.toString(),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                if (job.busy)
                  LinearProgressIndicator(
                    minHeight: 2,
                    value: job.phase == Phase.translating
                        ? job.completed / local.total
                        : null,
                  )
                else
                  const Divider(height: 8),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: _Pages(local, job, prefs, widget.library, _first),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Settings extends StatelessWidget {
  const _Settings(this.prefs);
  final ReaderPreferences prefs;
  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: ListenableBuilder(
        listenable: prefs,
        builder: (context, _) {
          final value = prefs.value;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Modo de lectura',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                children: [
                  for (final bilingual in [true, false])
                    ChoiceChip(
                      label: Text(bilingual ? 'Bilingüe' : 'Solo traducción'),
                      selected: value.bilingual == bilingual,
                      onSelected: (_) => prefs.update(bilingual: bilingual),
                    ),
                ],
              ),
              const Divider(),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text('Tamaño · ${value.size}'),
                  IconButton(
                    tooltip: 'Reducir texto',
                    icon: const Icon(Icons.remove),
                    onPressed: value.size <= 14
                        ? null
                        : () => prefs.update(size: value.size - 2),
                  ),
                  IconButton(
                    tooltip: 'Aumentar texto',
                    icon: const Icon(Icons.add),
                    onPressed: value.size >= 32
                        ? null
                        : () => prefs.update(size: value.size + 2),
                  ),
                ],
              ),
              if (prefs.storageError)
                const Text(
                  'No se pudieron conservar los ajustes en el dispositivo.',
                ),
            ],
          );
        },
      ),
    ),
  );
}

class _Pages extends StatefulWidget {
  const _Pages(this.chapter, this.job, this.prefs, this.library, this.first);
  final LibraryController library;
  final int first;
  final ChapterExtractionResult chapter;
  final ReadingSource job;
  final ReaderPreferences prefs;
  @override
  State<_Pages> createState() => _PagesState();
}

class _PagesState extends State<_Pages> {
  late int _start = widget.first - 1;
  late int _current = _start;
  bool _finished = false;
  final _viewport = GlobalKey();
  var _before = GlobalKey();
  var _after = GlobalKey();

  @override
  void initState() {
    super.initState();
    widget.prefs.addListener(_reflow);
  }

  @override
  void dispose() {
    widget.prefs.removeListener(_reflow);
    _save();
    super.dispose();
  }

  // Los dos tramos crecen desde el párrafo visible. Así, cambiar el tamaño
  // no obliga a medir todos los párrafos anteriores para calcular píxeles.
  int? _visible(GlobalKey key, bool reverse) {
    final list = key.currentContext?.findRenderObject() as RenderSliverList?;
    final viewport = _viewport.currentContext?.findRenderObject() as RenderBox?;
    if (list == null || viewport == null || !viewport.hasSize) return null;
    var child = reverse ? list.lastChild : list.firstChild;
    while (child != null) {
      final y = child.localToGlobal(Offset.zero, ancestor: viewport).dy;
      if (y + child.size.height > 0 && y < viewport.size.height) {
        final index = list.indexOf(child);
        return reverse ? _start - 1 - index : _start + index;
      }
      child = reverse ? list.childBefore(child) : list.childAfter(child);
    }
    return null;
  }

  void _save() => widget.library.move(
    widget.chapter.metadata.sourceUrl,
    _current + 1,
    finished: _finished,
  );

  void _track() =>
      _current = _visible(_before, true) ?? _visible(_after, false) ?? _current;

  bool _onScroll(Notification event) {
    final metrics = switch (event) {
      ScrollNotification(:final metrics) => metrics,
      ScrollMetricsNotification(:final metrics) => metrics,
      _ => null,
    };
    if (metrics == null) return false;
    _track();
    final ended = !_finished && metrics.extentAfter <= 0;
    _finished |= ended;
    // Escribir al detenerse, no en cada fotograma del desplazamiento.
    if (ended) _save();
    if (event is ScrollEndNotification) {
      // El aviso precede a la colocación del último desplazamiento.
      WidgetsBinding.instance
        ..addPostFrameCallback((_) {
          if (!mounted) return;
          _track();
          _save();
        })
        ..scheduleFrame();
    }
    return false;
  }

  void _reflow() {
    final first = _visible(_before, true) ?? _visible(_after, false) ?? _start;
    setState(() {
      _start = first;
      _before = GlobalKey();
      _after = GlobalKey();
    });
  }

  Widget _row(int index) {
    final prefs = widget.prefs.value;
    final p = ReadingParagraph.from(
      widget.chapter.paragraphs[index],
      widget.job,
    );
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final style = theme.textTheme.bodyLarge!.copyWith(
      fontSize: prefs.size.toDouble(),
      height: 1.62,
      letterSpacing: 0,
    );
    return Padding(
      key: ValueKey(p.original.id),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (prefs.bilingual) ...[
            Text(
              p.original.sourceText,
              locale: const Locale('ja'),
              style: style.copyWith(
                height: 1.8,
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
          ],
          Container(
            padding: prefs.bilingual ? const EdgeInsets.only(left: 12) : null,
            decoration: prefs.bilingual
                ? BoxDecoration(
                    border: Border(
                      left: BorderSide(
                        color: colors.primaryContainer,
                        width: 3,
                      ),
                    ),
                  )
                : null,
            child: p.translation != null
                ? Text(p.translation!, style: style)
                : Text(
                    switch (p.status) {
                      ReadingStatus.translating => 'Traduciendo…',
                      ReadingStatus.failed =>
                        'Error en el lote · traducción pendiente',
                      _ => 'Traducción pendiente · ${p.original.ordinal}',
                    },
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontStyle: FontStyle.italic,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SizedBox.expand(
    key: _viewport,
    child: NotificationListener<Notification>(
      onNotification: _onScroll,
      child: CustomScrollView(
        key: ObjectKey(_after),
        primary: false,
        center: _after,
        slivers: [
          if (_start > 0)
            SliverList.builder(
              key: _before,
              itemCount: _start,
              itemBuilder: (_, i) => _row(_start - 1 - i),
            ),
          SliverList.builder(
            key: _after,
            itemCount: widget.chapter.total - _start,
            itemBuilder: (_, i) => _row(_start + i),
          ),
        ],
      ),
    ),
  );
}
