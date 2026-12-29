/// Errores de navegación presentados al usuario.
sealed class BrowserFailure {
  const BrowserFailure(this.message, {this.detail});

  /// Mensaje principal comprensible para el usuario.
  final String message;

  /// Información técnica opcional (por ejemplo, código del WebView).
  final String? detail;

  @override
  String toString() => detail == null ? message : '$message ($detail)';
}

final class NetworkFailure extends BrowserFailure {
  const NetworkFailure({
    String message = 'No se pudo conectar con el sitio.',
    String? detail,
  }) : super(message, detail: detail);
}

final class SslFailure extends BrowserFailure {
  const SslFailure()
    : super(
        'No se pudo verificar el certificado de seguridad del sitio.',
        detail: 'La validación TLS permanece activada por seguridad.',
      );
}

final class HttpStatusFailure extends BrowserFailure {
  HttpStatusFailure(int statusCode)
    : super(_messageFor(statusCode), detail: 'HTTP $statusCode');

  static String _messageFor(int statusCode) {
    if (statusCode == 404) {
      return 'Página no encontrada (HTTP 404).';
    }
    if (statusCode >= 500) {
      return 'El servidor respondió con un error (HTTP $statusCode).';
    }
    return 'No se pudo cargar la página (HTTP $statusCode).';
  }
}

final class NavigationFailure extends BrowserFailure {
  const NavigationFailure({required String message, String? detail})
    : super(message, detail: detail);
}
