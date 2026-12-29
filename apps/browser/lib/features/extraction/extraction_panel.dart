import 'package:material_ui/material_ui.dart';

import 'chapter.dart';
import 'extraction_controller.dart';
import '../translation/translation_card.dart';
import '../translation/translation_controller.dart';
import '../library/library_controller.dart';
import '../reader/reader_preferences.dart';
import '../reader/reader_screen.dart';

class ExtractionButton extends StatelessWidget {
  const ExtractionButton({
    super.key,
    required this.controller,
    required this.job,
    required this.preferences,
    required this.library,
  });
  final LibraryController library;
  final ReaderPreferences preferences;
  final TranslationController job;
  final ExtractionController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final ready = controller.status == ExtractionStatus.ready;
      return IconButton(
        tooltip: controller.result != null
            ? 'Ver capítulo'
            : ready
            ? 'Extraer capítulo'
            : 'Extracción',
        icon: Icon(
          controller.result != null ? Icons.menu_book : Icons.article_outlined,
          color: ready || controller.result != null
              ? Theme.of(context).colorScheme.primary
              : null,
        ),
        onPressed: () {
          FocusScope.of(context).unfocus();
          showModalBottomSheet<void>(
            context: context,
            useSafeArea: true,
            isScrollControlled: true,
            showDragHandle: true,
            builder: (context) => SafeArea(
              child: FractionallySizedBox(
                heightFactor: 0.84,
                child: _Panel(controller, job, preferences, library),
              ),
            ),
          );
        },
      );
    },
  );
}

class _Panel extends StatelessWidget {
  const _Panel(this.controller, this.job, this.preferences, this.library);
  final LibraryController library;
  final ReaderPreferences preferences;
  final TranslationController job;
  final ExtractionController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final result = controller.result;
      final meta = result?.metadata;
      final theme = Theme.of(context);
      final ready =
          controller.status == ExtractionStatus.ready ||
          controller.status == ExtractionStatus.success;
      return Column(
        children: [
          ListTile(
            title: const Text('Extracción de capítulo'),
            trailing: IconButton(
              tooltip: 'Cerrar',
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          if (controller.busy) ...[
            const LinearProgressIndicator(),
            Text(
              controller.status == ExtractionStatus.checking
                  ? 'Comprobando el capítulo…'
                  : 'Extrayendo el capítulo…',
            ),
            TextButton(
              onPressed: controller.cancel,
              child: const Text('Cancelar'),
            ),
          ] else if (controller.candidate)
            FilledButton.icon(
              onPressed: ready ? controller.extract : controller.check,
              icon: const Icon(Icons.article_outlined),
              label: Text(
                !ready
                    ? 'Comprobar de nuevo'
                    : result == null
                    ? 'Extraer capítulo'
                    : 'Volver a extraer',
              ),
            ),
          if (controller.message case final message?)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(message, textAlign: TextAlign.center),
            ),
          if (meta != null && result != null)
            Expanded(
              child: ListView.builder(
                key: ValueKey(result.contentHash),
                padding: const EdgeInsets.all(16),
                itemCount: result.total + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (meta.novelTitle != null)
                          Text(
                            meta.novelTitle!,
                            style: theme.textTheme.titleMedium,
                          ),
                        Text(
                          meta.title ?? 'Capítulo',
                          style: theme.textTheme.headlineSmall,
                        ),
                        if (meta.authorName != null)
                          Text('Autor: ${meta.authorName}'),
                        Text(
                          '${meta.paragraphCount} párrafos',
                          style: theme.textTheme.labelLarge,
                        ),
                        if (!controller.busy) ...[
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            icon: const Icon(Icons.menu_book),
                            label: ListenableBuilder(
                              listenable: library,
                              builder: (_, _) {
                                final at =
                                    library.entry(meta.sourceUrl)?.ordinal ?? 1;
                                return Text(
                                  at > 1
                                      ? 'Continuar en el párrafo $at'
                                      : 'Abrir lector',
                                );
                              },
                            ),
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => ReaderScreen(
                                  job: job,
                                  preferences: preferences,
                                  library: library,
                                ),
                              ),
                            ),
                          ),
                          TranslationCard(job),
                        ],
                        const Divider(),
                      ],
                    );
                  }
                  final paragraph = result.paragraphs[index - 1];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${paragraph.ordinal}',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        Text(
                          paragraph.sourceText,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            height: 1.7,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      );
    },
  );
}
