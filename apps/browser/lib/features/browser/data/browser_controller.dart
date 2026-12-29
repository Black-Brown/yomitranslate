import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/errors/browser_failure.dart';
import '../../../core/storage/session_storage.dart';
import '../../../core/utils/url_normalizer.dart';
import '../domain/browser_state.dart';
import '../../extraction/extraction_controller.dart';
import 'web_error_mapper.dart';
import 'web_view_bridge.dart';

/// Controlador único de navegación: transforma eventos del WebView y
/// acciones del usuario en [BrowserState] y persiste la última URL.
class BrowserController extends ChangeNotifier {
  BrowserController({
    this.storage,
    String? initialTitle,
    String? initialUrl,
    WebViewBridge? bridge,
  }) : _state = BrowserState(
         currentUrl: initialUrl,
         title: initialTitle,
         addressInput: initialUrl ?? '',
         isLoading: initialUrl != null,
       ) {
    _bridge = bridge;
  }

  final SessionStorage? storage;
  final extraction = ExtractionController();
  bool get hasBridge => _bridge != null;
  WebViewBridge? _bridge;
  BrowserState _state;
  bool _disposed = false;

  /// Indica si la carga actual ya registró un error del marco principal.
  /// Evita que un `onLoadStop` posterior borre el error mostrado.
  bool _loadFailed = false;

  BrowserState get state => _state;

  @override
  void dispose() {
    _disposed = true;
    extraction.dispose();
    _bridge = null;
    super.dispose();
  }

  void attachBridge(WebViewBridge bridge) {
    if (_disposed) return;
    _bridge = bridge;
    notifyListeners();
    unawaited(_refreshHistoryFlags());
  }

  /// Registra el título informado por el WebView del marco principal.
  void handleTitleChanged(String? title) {
    final trimmed = title?.trim();
    final nextTitle = trimmed == null || trimmed.isEmpty ? null : trimmed;
    if (nextTitle == _state.title) {
      return;
    }
    _emit(_state.copyWith(title: nextTitle, clearTitle: nextTitle == null));
  }

  Future<void> loadAddress(String rawInput) async {
    final result = UrlNormalizer.normalize(rawInput);
    switch (result) {
      case UrlNormalizationFailure(:final message):
        _emit(_state.copyWith(addressError: message));
      case UrlNormalizationSuccess(:final url):
        extraction.navigate(url);
        _loadFailed = false;
        _emit(
          _state.copyWith(
            addressInput: url,
            currentUrl: url,
            isLoading: true,
            loadProgress: 0,
            clearFailure: true,
            clearAddressError: true,
          ),
        );
        final bridge = _bridge;
        if (storage != null) await _persistUrl(url);
        if (!_disposed) await bridge?.loadUrl(url);
    }
  }

  Future<void> loadUrl(String url) => loadAddress(url);

  void clearAddressError() {
    if (_state.addressError != null) {
      _emit(_state.copyWith(clearAddressError: true));
    }
  }

  void handleLoadStart(String? url) {
    extraction.navigate(url);
    final normalized = _navigableUrl(url);
    if (normalized == null) {
      return;
    }
    _loadFailed = false;
    _emit(
      _state.copyWith(
        currentUrl: normalized,
        addressInput: normalized,
        isLoading: true,
        loadProgress: 0,
        clearFailure: true,
        clearAddressError: true,
      ),
    );
    unawaited(_persistUrl(normalized));
    unawaited(_refreshHistoryFlags());
  }

  void handleVisitedHistory(String? raw) {
    final url = _navigableUrl(raw);
    if (url == null || _disposed) return;
    if (url != _state.currentUrl) {
      extraction.navigate(url, loaded: true);
      _emit(_state.copyWith(currentUrl: url, addressInput: url));
    }
    unawaited(_refreshHistoryFlags());
  }

  void handleProgressChanged(int progress) {
    if (_loadFailed) {
      return;
    }
    final clamped = progress.clamp(0, 100) / 100.0;
    _emit(_state.copyWith(loadProgress: clamped, isLoading: clamped < 1.0));
  }

  Future<void> handleLoadStop(String? url) async {
    final normalized = _navigableUrl(url);
    if (!_loadFailed) extraction.navigate(normalized, loaded: true);
    _emit(
      _state.copyWith(
        currentUrl: normalized ?? _state.currentUrl,
        addressInput: normalized ?? _state.addressInput,
        isLoading: false,
        loadProgress: 1,
        clearFailure: !_loadFailed,
      ),
    );
    if (normalized != null) {
      await _persistUrl(normalized);
    }
    await _refreshHistoryFlags();
  }

  void handleReceivedError({
    required String? url,
    required BrowserFailure failure,
    bool isForMainFrame = true,
  }) {
    if (!isForMainFrame) {
      return;
    }
    _loadFailed = true;
    extraction.navigate(null);
    final normalized = _navigableUrl(url) ?? _state.currentUrl;
    _emit(
      _state.copyWith(
        currentUrl: normalized,
        addressInput: normalized ?? _state.addressInput,
        isLoading: false,
        failure: failure,
      ),
    );
    unawaited(_refreshHistoryFlags());
  }

  Future<void> goBack() async {
    if (!_state.canGoBack || _bridge == null) {
      return;
    }
    _loadFailed = false;
    _emit(_state.copyWith(clearFailure: true));
    extraction.cancel();
    await _bridge!.goBack();
    await _refreshHistoryFlags();
  }

  Future<void> goForward() async {
    if (!_state.canGoForward || _bridge == null) {
      return;
    }
    _loadFailed = false;
    _emit(_state.copyWith(clearFailure: true));
    extraction.cancel();
    await _bridge!.goForward();
    await _refreshHistoryFlags();
  }

  Future<void> reload() async {
    if (_state.currentUrl == null) {
      return;
    }
    extraction.navigate(_state.currentUrl);
    _loadFailed = false;
    _emit(
      _state.copyWith(isLoading: true, loadProgress: 0, clearFailure: true),
    );
    final bridge = _bridge;
    if (bridge == null) {
      await loadAddress(_state.currentUrl!);
      return;
    }
    await bridge.reload();
  }

  Future<void> stopLoading() async {
    extraction.cancel();
    _loadFailed = false;
    await _bridge?.stopLoading();
    _emit(_state.copyWith(isLoading: false, clearFailure: true));
  }

  Future<void> _refreshHistoryFlags() async {
    final bridge = _bridge;
    if (bridge == null) {
      return;
    }
    try {
      final back = await bridge.canGoBack();
      if (_bridge != bridge) return;
      final forward = await bridge.canGoForward();
      if (_bridge != bridge) return;
      if (back == _state.canGoBack && forward == _state.canGoForward) {
        return;
      }
      _emit(_state.copyWith(canGoBack: back, canGoForward: forward));
    } catch (error) {
      logNavigationError(error);
    }
  }

  Future<void> _persistUrl(String url) async {
    try {
      if (!_disposed) await storage?.writeLastUrl(url);
    } catch (error) {
      // Un fallo de persistencia no debe interrumpir la navegación.
      logNavigationError(error);
    }
  }

  void _emit(BrowserState next) {
    if (_disposed) {
      return;
    }
    _state = next.currentUrl != _state.currentUrl
        ? next.copyWith(clearTitle: true)
        : next;
    notifyListeners();
  }

  static String? _navigableUrl(String? raw) {
    if (raw == null) {
      return null;
    }
    final uri = Uri.tryParse(raw);
    if (uri == null) {
      return null;
    }
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') {
      return null;
    }
    return raw;
  }
}
