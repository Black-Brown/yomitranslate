import 'package:material_ui/material_ui.dart';

import '../connection/connection_screen.dart';
import '../novels/chapter_repository.dart';
import 'translation_controller.dart';

class TranslationCard extends StatelessWidget {
  const TranslationCard(this.job, {super.key});
  final TranslationController job;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: job,
    builder: (context, _) {
      final status = switch (job.phase) {
        Phase.idle => 'Sin sincronizar',
        Phase.syncing => 'Sincronizando…',
        Phase.synced => 'Sincronizado',
        Phase.translating => 'Traduciendo · ${job.batches} lotes completados',
        Phase.complete => 'Traducción completa',
        Phase.paused => 'Guardado localmente · verifica la caché',
        Phase.failed => 'Proceso interrumpido',
      };
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(status, style: Theme.of(context).textTheme.titleSmall),
              Text('${job.completed} traducidos · ${job.pending} pendientes'),
              if (job.remote?.changed == true)
                const Text('Contenido nuevo o actualizado en el servidor.'),
              if (job.busy)
                LinearProgressIndicator(
                  value: job.phase == Phase.syncing
                      ? null
                      : job.completed / job.total,
                ),
              if (job.error != null)
                Text(
                  job.error.toString(),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (job.busy)
                TextButton(
                  onPressed: job.cancelling ? null : job.cancel,
                  child: Text(
                    job.cancelling
                        ? 'Esperando la petición enviada…'
                        : 'Detener tras la petición actual',
                  ),
                )
              else
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: () => job.run(translate: false),
                      child: const Text('Sincronizar y consultar'),
                    ),
                    FilledButton(
                      onPressed: job.confirmed && job.pending == 0
                          ? null
                          : () => job.run(translate: true),
                      child: Text(
                        job.phase == Phase.failed || job.phase == Phase.paused
                            ? 'Reanudar traducción'
                            : 'Traducir al español',
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => ConnectionScreen(job.connection),
                        ),
                      ),
                      child: const Text('Servidor y conexión'),
                    ),
                  ],
                ),
              if (job.confirmed && job.completed > 0)
                ExpansionTile(
                  title: const Text('Traducciones disponibles'),
                  children: [
                    SizedBox(height: 250, child: _Translations(job.items)),
                  ],
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _Translations extends StatelessWidget {
  const _Translations(this.items);
  final List<RemoteParagraph> items;
  @override
  Widget build(BuildContext context) => ListView.builder(
    primary: false,
    itemCount: items.length,
    itemBuilder: (context, index) {
      final item = items[index];
      return ListTile(
        leading: Text('${item.local.ordinal}'),
        title: Text(item.translation ?? 'Pendiente'),
      );
    },
  );
}
