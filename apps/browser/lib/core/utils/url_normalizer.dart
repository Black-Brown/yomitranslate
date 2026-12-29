/// Resultado de validar y normalizar una dirección introducida por el usuario.
sealed class UrlNormalizationResult {
  const UrlNormalizationResult();
}

final class UrlNormalizationSuccess extends UrlNormalizationResult {
  const UrlNormalizationSuccess(this.url);

  final String url;
}

final class UrlNormalizationFailure extends UrlNormalizationResult {
  const UrlNormalizationFailure(this.message);

  final String message;
}

/// Valida y normaliza direcciones web sin convertir texto de búsqueda en URLs.
///
/// Reglas:
/// - Vacío o con espacios internos: rechazado.
/// - Sin esquema: se antepone `https://`.
/// - Solo `http` y `https`; el esquema `http` explícito se conserva.
/// - El host debe ser un dominio con punto o `localhost`.
/// - Se normalizan esquema/host a minúsculas y se eliminan puertos por defecto.
abstract final class UrlNormalizer {
  static UrlNormalizationResult normalize(String raw) {
    final input = raw.trim();
    if (input.isEmpty) {
      return const UrlNormalizationFailure('Introduce una dirección web.');
    }
    if (input.contains(RegExp(r'\s'))) {
      return const UrlNormalizationFailure(
        'La dirección contiene espacios. Introduce una URL válida.',
      );
    }

    final hasScheme = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(input);
    final candidate = hasScheme ? input : 'https://$input';

    final uri = Uri.tryParse(candidate);
    if (uri == null) {
      return const UrlNormalizationFailure('La dirección web no es válida.');
    }

    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') {
      return const UrlNormalizationFailure(
        'Solo se admiten direcciones http y https.',
      );
    }
    if (uri.host.isEmpty || !_isValidHost(uri.host)) {
      return const UrlNormalizationFailure(
        'La dirección web no es válida. Revisa el dominio.',
      );
    }
    if (uri.hasPort && (uri.port < 1 || uri.port > 65535)) {
      return const UrlNormalizationFailure(
        'El puerto de la dirección no es válido.',
      );
    }

    final effectivePort = _effectivePort(scheme, uri);
    final normalized = Uri(
      scheme: scheme,
      userInfo: uri.userInfo.isEmpty ? null : uri.userInfo,
      host: uri.host.toLowerCase(),
      port: effectivePort == 0 ? null : effectivePort,
      path: uri.path,
      query: uri.hasQuery ? uri.query : null,
      fragment: uri.hasFragment ? uri.fragment : null,
    );

    return UrlNormalizationSuccess(normalized.toString());
  }

  static bool _isValidHost(String host) {
    if (host == 'localhost') {
      return true;
    }
    if (host.startsWith('.') || host.endsWith('.') || host.contains('..')) {
      return false;
    }
    final labels = host.split('.');
    if (labels.length < 2) {
      return false;
    }
    final labelPattern = RegExp(
      r'^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$',
      caseSensitive: false,
    );
    return labels.every((label) => labelPattern.hasMatch(label));
  }

  static int _effectivePort(String scheme, Uri uri) {
    if (!uri.hasPort) {
      return 0;
    }
    if ((scheme == 'http' && uri.port == 80) ||
        (scheme == 'https' && uri.port == 443)) {
      return 0;
    }
    return uri.port;
  }
}
