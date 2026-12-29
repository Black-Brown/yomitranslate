import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../features/tabs/data/tabs_controller.dart';
import 'router.dart';
import 'theme/app_theme.dart';

/// Widget raíz de YomiTranslate Browser.
class BrowserApp extends StatelessWidget {
  const BrowserApp({
    super.key,
    required this.tabsController,
    required this.version,
  });

  final TabsController tabsController;
  final String version;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'YomiTranslate Browser',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.system,
      onGenerateRoute: AppRouter.onGenerateRoute,
      initialRoute: AppRouter.browserRoute,
      onGenerateInitialRoutes: (initialRoute) => [
        AppRouter.onGenerateRoute(
          RouteSettings(
            name: initialRoute,
            arguments: BrowserRouteArguments(
              tabsController: tabsController,
              version: version,
            ),
          ),
        ),
      ],
      builder: (context, child) {
        // Barra de estado legible con el tema del sistema.
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Theme.of(context).colorScheme.surface,
            statusBarIconBrightness:
                Theme.of(context).brightness == Brightness.dark
                ? Brightness.light
                : Brightness.dark,
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}
