import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yomitranslate_browser/app/app.dart';
import 'package:yomitranslate_browser/features/tabs/data/tabs_controller.dart';
import 'package:yomitranslate_browser/main.dart';

void main() {
  testWidgets('muestra estado inicial y valida direcciones vacías', (
    tester,
  ) async {
    final tabs = TabsController();
    final controller = tabs.activeController;
    await tester.pumpWidget(
      BrowserApp(tabsController: tabs, version: kAppVersion),
    );

    expect(find.text('YomiTranslate Browser'), findsOneWidget);
    expect(find.text('Introduce una dirección web'), findsOneWidget);
    // Sin página cargada, atrás, adelante y recargar están deshabilitados.
    final iconButtons = find.byType(IconButton);
    expect(iconButtons, findsNWidgets(6));
    expect(find.byTooltip('Pestañas (1)'), findsOneWidget);
    for (final element in iconButtons.evaluate()) {
      final widget = element.widget as IconButton;
      if (widget.tooltip == 'Cargar dirección' ||
          widget.tooltip == 'Pestañas (1)' ||
          widget.tooltip == 'Opciones') {
        expect(widget.onPressed, isNotNull);
        continue;
      }
      expect(
        widget.onPressed,
        isNull,
        reason: 'No debe haber botones decorativos',
      );
    }

    await tester.tap(find.byTooltip('Cargar dirección'));
    await tester.pumpAndSettle();

    expect(find.text('Introduce una dirección web.'), findsOneWidget);
    expect(controller.state.hasPage, isFalse);
  });
}
