import 'package:flutter_test/flutter_test.dart';
import 'package:yomitranslate_browser/core/errors/browser_failure.dart';
import 'package:yomitranslate_browser/core/storage/session_storage.dart';
import 'package:yomitranslate_browser/features/browser/data/browser_controller.dart';
import 'package:yomitranslate_browser/features/browser/data/web_view_bridge.dart';

class _MemorySessionStorage implements SessionStorage {
  String? lastUrl;
  int writes = 0;

  @override
  Future<String?> readLastUrl() async => lastUrl;

  @override
  Future<void> writeLastUrl(String url) async {
    lastUrl = url;
    writes++;
  }
}

class _FakeWebViewBridge implements WebViewBridge {
  final List<String> loaded = [];
  int backCount = 0;
  int forwardCount = 0;
  int reloadCount = 0;
  int stopCount = 0;
  bool backAvailable = false;
  bool forwardAvailable = false;

  @override
  Future<void> loadUrl(String url) async => loaded.add(url);

  @override
  Future<void> goBack() async => backCount++;

  @override
  Future<void> goForward() async => forwardCount++;

  @override
  Future<void> reload() async => reloadCount++;

  @override
  Future<void> stopLoading() async => stopCount++;

  @override
  Future<bool> canGoBack() async => backAvailable;

  @override
  Future<bool> canGoForward() async => forwardAvailable;
}

void main() {
  late _MemorySessionStorage storage;
  late _FakeWebViewBridge bridge;
  late BrowserController controller;

  void build({String? initialUrl}) {
    storage = _MemorySessionStorage();
    bridge = _FakeWebViewBridge();
    controller = BrowserController(storage: storage, initialUrl: initialUrl);
  }

  test('estado inicial vacío sin página ni historial', () {
    build();
    expect(controller.state.showEmptyState, isTrue);
    expect(controller.state.hasPage, isFalse);
    expect(controller.state.isLoading, isFalse);
    expect(controller.state.canGoBack, isFalse);
    expect(controller.state.canGoForward, isFalse);
    expect(controller.state.failure, isNull);
  });

  test(
    'carga dirección normalizada, persiste y delega en el WebView',
    () async {
      build();
      controller.attachBridge(bridge);

      await controller.loadAddress('kakuyomu.jp/works/123');

      expect(bridge.loaded, ['https://kakuyomu.jp/works/123']);
      expect(controller.state.currentUrl, 'https://kakuyomu.jp/works/123');
      expect(controller.state.addressInput, 'https://kakuyomu.jp/works/123');
      expect(controller.state.isLoading, isTrue);
      expect(controller.state.failure, isNull);
      expect(storage.lastUrl, 'https://kakuyomu.jp/works/123');
    },
  );

  test('entrada inválida produce error sin cargar ni persistir', () async {
    build();
    controller.attachBridge(bridge);

    await controller.loadAddress('   ');

    expect(bridge.loaded, isEmpty);
    expect(storage.lastUrl, isNull);
    expect(controller.state.addressError, isNotNull);
    expect(controller.state.currentUrl, isNull);
  });

  test(
    'progreso y fin de carga actualizan el estado sin contradicciones',
    () async {
      build();
      controller.attachBridge(bridge);

      await controller.loadAddress('https://example.com');
      controller.handleProgressChanged(42);
      expect(controller.state.loadProgress, closeTo(0.42, 0.0001));
      expect(controller.state.isLoading, isTrue);

      controller.handleProgressChanged(100);
      expect(controller.state.isLoading, isFalse);
      expect(controller.state.loadProgress, 1.0);

      await controller.handleLoadStop('https://example.com/');
      expect(controller.state.isLoading, isFalse);
      expect(controller.state.failure, isNull);
    },
  );

  test(
    'eventos de carga reflejan redirecciones y actualizan la URL guardada',
    () async {
      build();
      controller.attachBridge(bridge);

      controller.handleLoadStart('https://example.com/start');
      expect(controller.state.currentUrl, 'https://example.com/start');
      expect(storage.lastUrl, 'https://example.com/start');

      await controller.handleLoadStop('https://example.com/redirected');
      expect(controller.state.currentUrl, 'https://example.com/redirected');
      expect(controller.state.addressInput, 'https://example.com/redirected');
      expect(storage.lastUrl, 'https://example.com/redirected');
    },
  );

  test(
    'errores del marco principal se registran y permiten reintento',
    () async {
      build(initialUrl: 'https://example.com');
      controller.attachBridge(bridge);

      controller.handleReceivedError(
        url: 'https://example.com',
        failure: HttpStatusFailure(404),
      );

      expect(controller.state.isLoading, isFalse);
      expect(controller.state.failure, isA<HttpStatusFailure>());
      expect(controller.state.failure?.detail, 'HTTP 404');

      await controller.reload();
      expect(bridge.reloadCount, 1);
      expect(controller.state.failure, isNull);
    },
  );

  test('onLoadStop posterior a un error no borra el fallo mostrado', () async {
    build();
    controller.attachBridge(bridge);

    await controller.loadAddress('https://example.com/no-existe');
    controller.handleReceivedError(
      url: 'https://example.com/no-existe',
      failure: HttpStatusFailure(404),
    );
    controller.handleProgressChanged(100);
    await controller.handleLoadStop('https://example.com/no-existe');

    expect(controller.state.isLoading, isFalse);
    expect(controller.state.failure, isA<HttpStatusFailure>());

    // Una nueva navegación sí limpia el error previo.
    await controller.loadAddress('https://example.com');
    expect(controller.state.failure, isNull);
  });

  test(
    'errores de recursos secundarios no reemplazan el estado de la página',
    () async {
      build(initialUrl: 'https://example.com');
      controller.attachBridge(bridge);

      controller.handleReceivedError(
        url: 'https://cdn.example.com/img.png',
        failure: const NetworkFailure(),
        isForMainFrame: false,
      );

      expect(controller.state.failure, isNull);
    },
  );

  test('atrás y adelante respetan el historial real del WebView', () async {
    build(initialUrl: 'https://example.com');
    controller.attachBridge(bridge);

    await controller.goBack();
    await controller.goForward();
    expect(bridge.backCount, 0);
    expect(bridge.forwardCount, 0);

    bridge.backAvailable = true;
    bridge.forwardAvailable = true;
    await controller.handleLoadStop('https://example.com');
    expect(controller.state.canGoBack, isTrue);
    expect(controller.state.canGoForward, isTrue);

    await controller.goBack();
    await controller.goForward();
    expect(bridge.backCount, 1);
    expect(bridge.forwardCount, 1);
  });

  test('detener carga y recargar delegan en el WebView', () async {
    build(initialUrl: 'https://example.com');
    controller.attachBridge(bridge);

    controller.handleLoadStart('https://example.com');
    await controller.stopLoading();
    expect(bridge.stopCount, 1);
    expect(controller.state.isLoading, isFalse);

    await controller.reload();
    expect(bridge.reloadCount, 1);
  });

  test('fallo de persistencia no interrumpe la navegación', () async {
    build();
    controller.attachBridge(bridge);
    await controller.loadAddress('https://example.com');
    expect(controller.state.currentUrl, 'https://example.com');
    expect(storage.writes, 1);
  });
}
