import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yomitranslate_browser/core/api/api_client.dart';
import 'package:yomitranslate_browser/core/security/token_store.dart';
import 'package:yomitranslate_browser/features/connection/connection_controller.dart';
import 'package:yomitranslate_browser/features/connection/connection_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test('base HTTPS validada y sin secretos ni parámetros', () {
    for (final address in [
      'http://remote.test',
      'file:///x',
      'https://x@y.com',
      'https://site.test/?key=x',
      'https://site.test/#x',
      'https://site.test/../a',
      'https://x:99999',
    ]) {
      expect(() => ApiConfig(address), throwsA(isA<ApiError>()));
    }
    expect(
      ApiConfig('https://example.org/api/v1/').base,
      'https://example.org/api/v1',
    );
  });
  test('GET público y POST autenticado JSON UTF-8 sin redirecciones', () async {
    final requests = <http.Request>[];
    final api = ApiClient(
      ApiConfig(),
      token: 'fixture',
      client: MockClient((r) async {
        requests.add(r);
        return http.Response.bytes(utf8.encode('{"title":"夜"}'), 201);
      }),
    );
    await api.get('health');
    expect(await api.post('novels', {'title': '夜'}), {'title': '夜'});
    expect(requests.first.method, 'GET');
    expect(requests.first.headers['authorization'], isNull);
    final r = requests.last;
    expect(r.method, 'POST');
    expect(r.url.toString(), '${ApiConfig.defaultUrl}/novels');
    expect(r.headers['authorization'], 'Bearer fixture');
    expect(r.headers['content-type'], contains('application/json'));
    expect(r.followRedirects, isFalse);
    expect(jsonDecode(utf8.decode(r.bodyBytes)), {'title': '夜'});
  });
  for (final entry in {
    302: Problem.response,
    400: Problem.badRequest,
    401: Problem.unauthorized,
    403: Problem.forbidden,
    404: Problem.missing,
    408: Problem.timeout,
    409: Problem.conflict,
    413: Problem.size,
    429: Problem.rate,
    500: Problem.server,
    502: Problem.provider,
    200: Problem.json,
  }.entries) {
    test(
      'HTTP ${entry.key}: no refleja secretos ni presupone errores JSON',
      () async {
        final api = ApiClient(
          ApiConfig(),
          client: MockClient(
            (_) async => http.Response(
              entry.key == 401 ? '{"error":{"message":"secret"}}' : 'secret',
              entry.key,
            ),
          ),
        );
        await expectLater(
          api.get('novels'),
          throwsA(
            isA<ApiError>()
                .having((e) => e.kind, 'tipo', entry.value)
                .having(
                  (e) => e.toString(),
                  'mensaje',
                  isNot(contains('secret')),
                ),
          ),
        );
      },
    );
  }
  test('timeout real del cliente y desconexión', () async {
    final client = ApiClient(
      ApiConfig(ApiConfig.defaultUrl, const Duration(milliseconds: 10)),
      client: MockClient((r) async {
        if (r.url.path.endsWith('health')) {
          throw const SocketException('offline');
        }
        return Completer<http.Response>().future;
      }),
    );
    await expectLater(
      client.get('health'),
      throwsA(
        isA<ApiError>().having((e) => e.kind, 'tipo', Problem.connection),
      ),
    );
    await expectLater(
      client.get('novels'),
      throwsA(isA<ApiError>().having((e) => e.kind, 'tipo', Problem.timeout)),
    );
  });
  test('bóveda segura: guarda, aísla por base, actualiza y elimina', () async {
    const store = TokenStore();
    final config = ApiConfig();
    await store.set(config, 'fixture');
    expect(await store.read(config), 'fixture');
    expect(await store.read(ApiConfig('https://other.test/api/v1')), isNull);
    await store.set(config, 'replacement');
    expect(await store.read(config), 'replacement');
    await store.set(config, null);
    expect(await store.read(config), isNull);
  });
  testWidgets(
    'configuración oculta el token y distingue 401, configuración y disponibilidad',
    (tester) async {
      var mode = 0;
      final connection = ConnectionController(
        factory: (config, token) => ApiClient(
          config,
          token: token,
          client: MockClient((request) async {
            if (request.url.path.endsWith('/health')) {
              return http.Response(
                '{"service":"yomitranslate-server","status":"ok"}',
                200,
              );
            }
            if (mode == 0) return http.Response('unauthorized', 401);
            return http.Response(
              jsonEncode({
                'provider': 'mock',
                'model': 'test',
                'available': mode == 1,
              }),
              200,
            );
          }),
        ),
      );
      await tester.pumpWidget(MaterialApp(home: ConnectionScreen(connection)));
      final field = find.byType(TextField).last;
      expect(tester.widget<TextField>(field).obscureText, isTrue);
      Future<void> check() async {
        await tester.tap(find.text('Guardar y probar'));
        await tester.pumpAndSettle();
      }

      await check();
      expect(find.text('Conectado'), findsOneWidget);
      expect(find.textContaining('401'), findsOneWidget);
      mode = 1;
      await tester.enterText(field, 'fixture');
      await check();
      expect(find.textContaining('No garantiza'), findsOneWidget);
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      mode = 2;
      await check();
      expect(find.textContaining('no configurado'), findsOneWidget);
    },
  );
}
