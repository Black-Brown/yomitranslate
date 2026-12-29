import 'package:material_ui/material_ui.dart';

import '../features/browser/presentation/browser_screen.dart';
import '../features/tabs/data/tabs_controller.dart';

/// Punto de entrada de la navegación de la aplicación.
///
/// En YTB-01 existe una única ruta (el navegador); se mantiene aislada
/// para incorporar futuras pantallas (pestañas, biblioteca, ajustes) sin
/// reestructurar `main.dart`.
abstract final class AppRouter {
  static const String browserRoute = '/';

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    switch (settings.name) {
      case browserRoute:
        final args = settings.arguments as BrowserRouteArguments?;
        return MaterialPageRoute<void>(
          builder: (_) => BrowserScreen(
            tabsController: args!.tabsController,
            version: args.version,
          ),
        );
      default:
        return MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(title: const Text('Ruta no encontrada')),
            body: const Center(child: Text('Ruta desconocida')),
          ),
        );
    }
  }
}

class BrowserRouteArguments {
  const BrowserRouteArguments({
    required this.tabsController,
    required this.version,
  });

  final TabsController tabsController;
  final String version;
}
