import 'package:flutter_test/flutter_test.dart';
import 'package:yomitranslate_browser/core/utils/url_normalizer.dart';

void main() {
  group('UrlNormalizer.normalize', () {
    test('conserva HTTPS de Kakuyomu', () {
      const input =
          'https://kakuyomu.jp/works/1177354054882530555/episodes/1177354054882530683';
      final result = UrlNormalizer.normalize(input);
      expect(result, isA<UrlNormalizationSuccess>());
      expect((result as UrlNormalizationSuccess).url, input);
    });

    test('conserva el esquema http explícito', () {
      final result = UrlNormalizer.normalize('http://example.com');
      expect(result, isA<UrlNormalizationSuccess>());
      expect((result as UrlNormalizationSuccess).url, 'http://example.com');
    });

    test('normaliza una entrada sin esquema a HTTPS', () {
      final result = UrlNormalizer.normalize('example.com/ruta');
      expect(result, isA<UrlNormalizationSuccess>());
      expect(
        (result as UrlNormalizationSuccess).url,
        'https://example.com/ruta',
      );
    });

    test('recorta espacios en los extremos', () {
      final result = UrlNormalizer.normalize('  https://kakuyomu.jp/  ');
      expect(result, isA<UrlNormalizationSuccess>());
      expect((result as UrlNormalizationSuccess).url, 'https://kakuyomu.jp/');
    });

    test('minimiza esquema y host, elimina puerto por defecto', () {
      final result = UrlNormalizer.normalize('HTTPS://Example.COM:443/a');
      expect(result, isA<UrlNormalizationSuccess>());
      expect((result as UrlNormalizationSuccess).url, 'https://example.com/a');
    });

    test('admite localhost con puerto', () {
      final result = UrlNormalizer.normalize('http://localhost:8080/test');
      expect(result, isA<UrlNormalizationSuccess>());
      expect(
        (result as UrlNormalizationSuccess).url,
        'http://localhost:8080/test',
      );
    });

    test('rechaza entrada vacía', () {
      final result = UrlNormalizer.normalize('   ');
      expect(result, isA<UrlNormalizationFailure>());
      expect(
        (result as UrlNormalizationFailure).message,
        contains('Introduce'),
      );
    });

    test('no convierte texto de búsqueda en URL', () {
      for (final input in [
        'novelas japonesas',
        'kakuyomu novela',
        'example .com',
      ]) {
        final result = UrlNormalizer.normalize(input);
        expect(
          result,
          isA<UrlNormalizationFailure>(),
          reason: 'Entrada: $input',
        );
      }
    });

    test('rechaza esquemas no web', () {
      for (final input in [
        'javascript:alert(1)',
        'ftp://example.com',
        'file:///etc/passwd',
      ]) {
        final result = UrlNormalizer.normalize(input);
        expect(
          result,
          isA<UrlNormalizationFailure>(),
          reason: 'Entrada: $input',
        );
      }
    });

    test('rechaza dominios malformados', () {
      for (final input in [
        'https://',
        'https://example',
        'https://.example.com',
        'https://exa mple.com',
      ]) {
        final result = UrlNormalizer.normalize(input);
        expect(
          result,
          isA<UrlNormalizationFailure>(),
          reason: 'Entrada: $input',
        );
      }
    });
  });
}
