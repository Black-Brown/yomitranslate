import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yomitranslate_browser/core/errors/browser_failure.dart';
import 'package:yomitranslate_browser/features/browser/data/web_view_bridge.dart';
import 'package:yomitranslate_browser/features/browser/presentation/browser_screen.dart';
import 'package:yomitranslate_browser/features/tabs/data/tabs_controller.dart';
import 'package:yomitranslate_browser/main.dart';

class _History implements WebViewBridge {
  final urls = <String>[];
  int index = -1;
  @override
  Future<void> loadUrl(String url) async {
    urls.add(url);
    index++;
  }

  @override
  Future<bool> canGoBack() async => index > 0;
  @override
  Future<bool> canGoForward() async => index < urls.length - 1;
  @override
  Future<void> goBack() async => index--;
  @override
  Future<void> goForward() async => index++;
  @override
  Future<void> reload() async {}
  @override
  Future<void> stopLoading() async {}
}

void main() {
  test('crea, selecciona y cierra conservando orden e IDs', () {
    final tabs = TabsController();
    addTearDown(tabs.dispose);
    final first = tabs.activeTabId;
    tabs.addTab();
    final middle = tabs.activeTabId;
    tabs.addTab();
    final last = tabs.activeTabId;
    expect({first, middle, last}, hasLength(3));
    tabs.selectTab(middle);
    expect(tabs.activeTabId, middle);
    tabs.closeTab(middle);
    expect(tabs.activeTabId, last);
    expect(tabs.tabs.map((t) => t.id), [first, last]);
    expect(tabs.tabs.map((t) => t.position), [0, 1]);
    tabs.closeTab(first);
    expect(tabs.activeTabId, last);
    tabs.closeTab(last);
    expect(tabs.tabCount, 1);
    expect(tabs.activeTabId, isNot(last));
    expect(tabs.activeController.state.showEmptyState, isTrue);
  });

  test(
    'historial, progreso, errores y eventos tardíos independientes',
    () async {
      final tabs = TabsController();
      addTearDown(tabs.dispose);
      final first = tabs.activeController;
      final id = tabs.activeTabId;
      final history = _History();
      first.attachBridge(history);
      await first.loadAddress('example.com');
      await first.loadAddress('example.com/2');
      await first.handleLoadStop('https://example.com/2');
      tabs.addTab();
      final second = tabs.activeController;
      final other = _History();
      second.attachBridge(other);
      await second.loadAddress('kakuyomu.jp');
      await second.handleLoadStop('https://kakuyomu.jp');
      final before = second.state;
      first.handleProgressChanged(33);
      first.handleReceivedError(url: null, failure: const NetworkFailure());
      expect(second.state, same(before));
      expect(tabs.tabs.first.canGoBack, isTrue);
      expect(tabs.tabs.last.canGoBack, isFalse);
      tabs.selectTab(id);
      await tabs.activeController.goBack();
      expect(tabs.tabs.first.canGoForward, isTrue);
      expect(history.index, 0);
      expect(other.urls, ['https://kakuyomu.jp']);
      tabs.closeTab(id);
      await first.handleLoadStop('https://example.com/late');
      expect(tabs.controllerFor(id), isNull);
      expect(tabs.activeController.state, same(before));
    },
  );

  testWidgets('selector crea, cambia y desmonta sólo la vista cerrada', (
    tester,
  ) async {
    final tabs = TabsController();
    final created = <String>[];
    final disposed = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: BrowserScreen(
          tabsController: tabs,
          version: kAppVersion,
          webViewBuilder: (page) {
            final url = page.state.currentUrl!;
            created.add(url);
            return _View(() => disposed.add(url));
          },
        ),
      ),
    );
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    final first = tabs.activeController;
    await first.handleLoadStop('https://example.com');
    first.handleTitleChanged('Primera');
    await tester.pump();
    await tap(find.byTooltip('Pestañas (1)'));
    await tap(find.text('Nueva'));
    expect(tabs.activeController.state.showEmptyState, isTrue);
    await tabs.activeController.handleLoadStop('https://kakuyomu.jp');
    await tester.pump();
    await tap(find.byTooltip('Pestañas (2)'));
    await tap(find.text('Primera'));
    expect(tabs.activeController, same(first));
    expect(disposed, isEmpty);
    await tap(find.byTooltip('Pestañas (2)'));
    await tap(find.byTooltip('Cerrar pestaña').first);
    expect(disposed, ['https://example.com']);
    expect(created, ['https://example.com', 'https://kakuyomu.jp']);
    await tester.pumpWidget(const SizedBox());
    expect(disposed, created);
  });
}

class _View extends StatefulWidget {
  const _View(this.onDispose);
  final VoidCallback onDispose;
  @override
  State<_View> createState() => _ViewState();
}

class _ViewState extends State<_View> {
  @override
  Widget build(BuildContext context) => const SizedBox.expand();
  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }
}
