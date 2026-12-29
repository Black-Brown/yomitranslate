import 'package:yomitranslate_browser/core/errors/browser_failure.dart';

/// Estado inmutable y único del navegador.
///
/// La interfaz y el controlador WebView leen exclusivamente este estado,
/// evitando historiales o indicadores de carga contradictorios.
class BrowserState {
  const BrowserState({
    this.currentUrl,
    this.title,
    this.addressInput = '',
    this.loadProgress = 0,
    this.isLoading = false,
    this.canGoBack = false,
    this.canGoForward = false,
    this.failure,
    this.addressError,
  });

  /// URL de la página actual, o `null` antes de abrir cualquier página.
  final String? currentUrl;

  /// Título del documento informado por el WebView, si está disponible.
  final String? title;

  /// Texto mostrado en la barra de direcciones.
  final String addressInput;

  /// Progreso de carga en el rango `0..1`.
  final double loadProgress;

  final bool isLoading;
  final bool canGoBack;
  final bool canGoForward;

  /// Error de carga de la página actual, si existe.
  final BrowserFailure? failure;

  /// Mensaje de validación de la dirección introducida, si existe.
  final String? addressError;

  bool get hasPage => currentUrl != null;

  bool get showEmptyState => !hasPage && failure == null && !isLoading;

  BrowserState copyWith({
    String? currentUrl,
    bool clearCurrentUrl = false,
    String? title,
    bool clearTitle = false,
    String? addressInput,
    double? loadProgress,
    bool? isLoading,
    bool? canGoBack,
    bool? canGoForward,
    BrowserFailure? failure,
    bool clearFailure = false,
    String? addressError,
    bool clearAddressError = false,
  }) {
    return BrowserState(
      currentUrl: clearCurrentUrl ? null : (currentUrl ?? this.currentUrl),
      title: clearTitle ? null : (title ?? this.title),
      addressInput: addressInput ?? this.addressInput,
      loadProgress: loadProgress ?? this.loadProgress,
      isLoading: isLoading ?? this.isLoading,
      canGoBack: canGoBack ?? this.canGoBack,
      canGoForward: canGoForward ?? this.canGoForward,
      failure: clearFailure ? null : (failure ?? this.failure),
      addressError: clearAddressError
          ? null
          : (addressError ?? this.addressError),
    );
  }
}
