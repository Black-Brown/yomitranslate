import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../translation/translation_controller.dart';
import 'in_page_controller.dart';

/// Controles de la página. Ocupan su propia franja y no tapan el texto.
class InPageBar extends StatelessWidget {
  const InPageBar(this.page, {super.key});
  final InPageController page;

  String _status() {
    final job = page.job;
    if (page.working || page.extraction.busy) return 'Leyendo el capítulo…';
    if (job.phase == Phase.syncing) return 'Sincronizando…';
    if (!page.active || job.total == 0) return 'Capítulo sin traducir';
    final percent = (job.completed * 100 / job.total)
        .toStringAsFixed(1)
        .replaceFirst('.', ',');
    final label = switch (job.phase) {
      Phase.translating => 'Traduciendo',
      Phase.failed => 'Error',
      Phase.paused => 'Detenido',
      _ => 'Traducido',
    };
    return '$label: ${job.completed}/${job.total} · $percent %';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: page,
    builder: (context, _) {
      if (!page.extraction.candidate) return const SizedBox.shrink();
      final job = page.job;
      final theme = Theme.of(context);
      final bilingual = page.preferences.value.bilingual;
      final error = page.message ?? job.error?.toString();
      final pending = !page.active || !job.confirmed || job.pending > 0;
      return Material(
        color: theme.colorScheme.surfaceContainer,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (page.busy)
              LinearProgressIndicator(
                minHeight: 2,
                value: job.phase == Phase.translating && job.total > 0
                    ? job.completed / job.total
                    : null,
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'JA → ES',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        Text(
                          _status(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium,
                        ),
                      ],
                    ),
                  ),
                  if (page.active) ...[
                    IconButton(
                      tooltip: bilingual
                          ? 'Cambiar a solo español'
                          : 'Cambiar a bilingüe',
                      visualDensity: VisualDensity.compact,
                      isSelected: !bilingual,
                      icon: const Icon(Icons.translate),
                      onPressed: page.visible
                          ? () => page.setBilingual(!bilingual)
                          : null,
                    ),
                    IconButton(
                      tooltip: page.visible
                          ? 'Ocultar traducciones'
                          : 'Mostrar traducciones',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        page.visible
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                      onPressed: page.toggleVisible,
                    ),
                    if (!page.busy)
                      IconButton(
                        tooltip: 'Actualizar traducciones',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.sync),
                        onPressed: () => unawaited(page.refresh()),
                      ),
                  ],
                  if (job.busy)
                    IconButton(
                      tooltip: job.cancelling
                          ? 'Esperando la petición enviada'
                          : 'Detener traducción',
                      icon: const Icon(Icons.stop_circle_outlined),
                      onPressed: job.cancelling ? null : job.cancel,
                    )
                  else if (pending)
                    FilledButton(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      onPressed: page.busy
                          ? null
                          : () => unawaited(page.translate()),
                      child: Text(
                        page.active && job.completed > 0
                            ? 'Reanudar'
                            : 'Traducir',
                      ),
                    ),
                ],
              ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    error,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}
