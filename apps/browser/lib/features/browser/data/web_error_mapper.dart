import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../../core/errors/browser_failure.dart';

/// Traduce errores del WebView a mensajes comprensibles en español.
BrowserFailure mapWebResourceError(WebResourceError error) {
  final type = error.type.toString();
  final description = error.description;
  final lowerDescription = description.toLowerCase();

  if (type.contains('SSL') ||
      type.contains('CERTIFICATE') ||
      lowerDescription.contains('certificate') ||
      lowerDescription.contains('ssl')) {
    return const SslFailure();
  }
  if (type.contains('NAME_NOT_RESOLVED') ||
      type.contains('HOST_LOOKUP') ||
      lowerDescription.contains('name not resolved')) {
    return NetworkFailure(
      message: 'No se encontró el servidor del sitio.',
      detail: description,
    );
  }
  if (type.contains('INTERNET_DISCONNECTED') ||
      type.contains('CONNECTION') ||
      lowerDescription.contains('internet')) {
    return NetworkFailure(detail: description);
  }
  if (type.contains('TIMEOUT')) {
    return NetworkFailure(
      message: 'La carga del sitio tardó demasiado.',
      detail: description,
    );
  }
  return NavigationFailure(
    message: 'No se pudo cargar la página.',
    detail: description,
  );
}

/// Convierte un estado HTTP de error de recurso principal en [BrowserFailure].
BrowserFailure mapHttpStatusFailure(int statusCode, String? description) {
  final failure = HttpStatusFailure(statusCode);
  if (description == null || description.trim().isEmpty) {
    return failure;
  }
  return NavigationFailure(
    message: failure.message,
    detail: description.trim(),
  );
}

void logNavigationError(Object error) {
  debugPrint('[YomiTranslate Browser] $error');
}
