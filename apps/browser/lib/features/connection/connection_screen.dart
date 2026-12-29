import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import 'connection_controller.dart';

class ConnectionScreen extends StatefulWidget {
  const ConnectionScreen(this.connection, {super.key});
  final ConnectionController connection;
  @override
  State<ConnectionScreen> createState() => _ConnectionScreenState();
}

class _ConnectionScreenState extends State<ConnectionScreen> {
  ConnectionController get connection => widget.connection;
  late final url = TextEditingController(text: connection.config.base);
  late final timeout = TextEditingController(
    text: '${connection.config.timeout.inSeconds}',
  );
  final token = TextEditingController();
  String? notice;
  @override
  void dispose() {
    url.dispose();
    timeout.dispose();
    token.dispose();
    super.dispose();
  }

  Future<void> save({bool test = false, bool remove = false}) async {
    FocusScope.of(context).unfocus();
    final seconds = int.tryParse(timeout.text);
    if (seconds == null || seconds < 1 || seconds > 600) {
      setState(
        () => notice = 'El tiempo de espera debe ser de 1 a 600 segundos.',
      );
      return;
    }
    try {
      final next = ApiConfig(url.text, Duration(seconds: seconds));
      setState(() => notice = null);
      await connection.configure(
        next,
        token: token.text.trim().isEmpty ? null : token.text,
        remove: remove,
        test: test,
      );
      if (!mounted) return;
      token.clear();
      setState(
        () => notice = connection.error == null && !test
            ? (remove ? 'Token eliminado.' : 'Configuración guardada.')
            : null,
      );
    } on ApiError catch (e) {
      setState(() => notice = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Servidor y conexión')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: connection,
        builder: (context, _) {
          final c = connection;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextField(
                controller: url,
                enabled: !c.busy,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'URL base HTTPS',
                  helperText: 'Incluye la ruta /api/v1',
                ),
              ),
              TextField(
                controller: timeout,
                enabled: !c.busy,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Tiempo de espera (segundos)',
                ),
              ),
              TextField(
                controller: token,
                enabled: !c.busy,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                autofillHints: null,
                decoration: const InputDecoration(
                  labelText: 'Token Bearer opcional',
                  helperText: 'Solo el valor. Vacío conserva el de esa URL.',
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                children: [
                  FilledButton(
                    onPressed: c.busy ? null : () => save(test: true),
                    child: const Text('Guardar y probar'),
                  ),
                  OutlinedButton(
                    onPressed: c.busy ? null : () => save(),
                    child: const Text('Guardar'),
                  ),
                  TextButton(
                    onPressed: c.busy ? null : () => save(remove: true),
                    child: const Text('Eliminar token de esta URL'),
                  ),
                ],
              ),
              if (c.busy) const LinearProgressIndicator(),
              if (notice != null) Text(notice!),
              const Divider(),
              Text(c.config.base),
              Text(c.hasToken ? 'Token guardado' : 'Sin token'),
              Text(
                c.connected
                    ? 'Conectado'
                    : c.error == null
                    ? 'Sin comprobar'
                    : 'Conexión sin confirmar',
              ),
              Text(c.authorized ? 'Acceso autorizado' : 'Acceso sin confirmar'),
              if (c.provider != null) Text(c.provider!),
              Text(switch (c.available) {
                true =>
                  'Proveedor configurado. No garantiza disponibilidad remota.',
                false => 'Proveedor no configurado o no disponible.',
                null => 'Estado del proveedor desconocido.',
              }),
              if (c.error != null)
                Text(
                  c.error.toString(),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          );
        },
      ),
    ),
  );
}
