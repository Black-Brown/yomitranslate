import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yomitranslate_browser/core/errors/browser_failure.dart';
import 'package:yomitranslate_browser/features/browser/data/web_error_mapper.dart';

void main() {
  group('mapWebResourceError', () {
    test('detecta errores de certificado y SSL', () {
      final failure = mapWebResourceError(
        WebResourceError(
          description: 'net::ERR_CERT_AUTHORITY_INVALID',
          type: WebResourceErrorType.FAILED_SSL_HANDSHAKE,
        ),
      );
      expect(failure, isA<SslFailure>());
      expect(failure.message, contains('certificado'));
    });

    test('detecta errores de red por nombre no resuelto', () {
      final failure = mapWebResourceError(
        WebResourceError(
          description: 'net::ERR_NAME_NOT_RESOLVED',
          type: WebResourceErrorType.HOST_LOOKUP,
        ),
      );
      expect(failure, isA<NetworkFailure>());
      expect(failure.message, contains('servidor'));
    });

    test('clasifica otros errores como fallo de navegación', () {
      final failure = mapWebResourceError(
        WebResourceError(
          description: 'net::ERR_UNKNOWN',
          type: WebResourceErrorType.UNKNOWN,
        ),
      );
      expect(failure, isA<NavigationFailure>());
      expect(failure.detail, 'net::ERR_UNKNOWN');
    });
  });

  group('mapHttpStatusFailure', () {
    test('mensaje comprensible para 404 y 5xx', () {
      expect(HttpStatusFailure(404).message, contains('no encontrada'));
      expect(HttpStatusFailure(503).message, contains('servidor'));
      expect(mapHttpStatusFailure(403, 'Forbidden').detail, 'Forbidden');
    });
  });
}
