import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Operaciones del WebView que el controlador necesita.
///
/// Permite probar la lógica de navegación sin instanciar un WebView nativo.
abstract interface class WebViewBridge {
  Future<void> loadUrl(String url);
  Future<void> goBack();
  Future<void> goForward();
  Future<void> reload();
  Future<void> stopLoading();
  Future<bool> canGoBack();
  Future<bool> canGoForward();
}

/// Adaptador concreto sobre [InAppWebViewController].
class InAppWebViewBridge implements WebViewBridge {
  InAppWebViewBridge(this._controller);

  final InAppWebViewController _controller;

  @override
  Future<void> loadUrl(String url) =>
      _controller.loadUrl(urlRequest: URLRequest(url: WebUri(url)));

  @override
  Future<void> goBack() => _controller.goBack();

  @override
  Future<void> goForward() => _controller.goForward();

  @override
  Future<void> reload() => _controller.reload();

  @override
  Future<void> stopLoading() => _controller.stopLoading();

  @override
  Future<bool> canGoBack() => _controller.canGoBack();

  @override
  Future<bool> canGoForward() => _controller.canGoForward();
}
