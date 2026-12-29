import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:developer' as developer;

import 'package:http/http.dart' as http;

typedef Json = Map<String, dynamic>;

enum Problem {
  configuration('Usa una URL HTTPS sin credenciales, consulta ni fragmento.'),
  secure('No se pudo acceder al almacenamiento seguro.'),
  storage('No se pudo guardar o consultar el progreso local.'),
  connection('Servidor no disponible. Comprueba la conexión.'),
  timeout('Tiempo de espera agotado. Comprueba la caché antes de continuar.'),
  badRequest('Solicitud no válida. Revisa los datos del capítulo.'),
  unauthorized('Falta el token o no es válido.'),
  forbidden('Acceso denegado.'),
  missing('Recurso no encontrado.'),
  conflict('Conflicto de datos. Sincroniza de nuevo.'),
  rate('Demasiadas solicitudes. Inténtalo más tarde.'),
  server('Error del servidor.'),
  provider('Error del proveedor de traducción.'),
  json('El servidor no devolvió JSON válido.'),
  response('Respuesta inesperada del servidor.'),
  sync(
    'El capítulo remoto no coincide con la extracción. Sincroniza de nuevo.',
  ),
  paragraph('Párrafo no válido.'),
  unsynced('Primero extrae y sincroniza el capítulo.'),
  busy('Este capítulo ya se está procesando en otra pestaña.'),
  size('El capítulo supera el límite de 1 MiB por solicitud.'),
  partial('El lote quedó incompleto. Puedes reanudar los pendientes.'),
  cancelled('Proceso detenido. Una petición enviada puede haberse guardado.');

  const Problem(this.message);
  final String message;
}

class ApiError implements Exception {
  const ApiError(this.kind, {this.status, this.detail});
  final Problem kind;
  final int? status;
  final String? detail;
  bool get transient => const {
    Problem.connection,
    Problem.timeout,
    Problem.server,
    Problem.rate,
    Problem.provider,
  }.contains(kind);
  @override
  String toString() =>
      '${status == null ? "" : "HTTP $status · "}${detail ?? kind.message}';
}

Json object(Object? value) {
  if (value is! Json) throw const ApiError(Problem.response);
  return value;
}

class ApiConfig {
  static const defaultUrl = 'https://yomitranslate-api.onrender.com/api/v1';
  ApiConfig([
    String url = defaultUrl,
    this.timeout = const Duration(seconds: 90),
  ]) : base = _validate(url);
  final String base;
  final Duration timeout;
  static String _validate(String raw) {
    final value = raw.trim();
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.port < 1 ||
        uri.port > 65535 ||
        !RegExp(r'^https://[a-zA-Z0-9.-]+(:[0-9]+)?(/[a-zA-Z0-9_-]+)*/?$')
            .hasMatch(value)) {
      throw const ApiError(Problem.configuration);
    }
    return uri.toString().replaceFirst(RegExp(r'/$'), '');
  }
}

class ApiClient {
  ApiClient(this.config, {this._token, http.Client? client})
    : _client = client ?? http.Client();
  final ApiConfig config;
  final http.Client _client;
  final String? _token;
  void close() => _client.close();

  static List<int> encode(Json body) {
    final bytes = utf8.encode(jsonEncode(body));
    if (bytes.length > 1048576) throw const ApiError(Problem.size);
    return bytes;
  }

  Future<Object?> get(String path) => _request(path, null);
  Future<Object?> post(String path, Json body) => _request(path, encode(body));

  Future<Object?> _request(String path, List<int>? bytes) async {
    try {
      return await _send(path, bytes);
    } on ApiError catch (error) {
      developer.log(
        '${bytes == null ? "GET" : "POST"} ${error.kind.name} ${error.status ?? "-"}',
        name: 'YomiTranslate.api',
      );
      rethrow;
    }
  }

  Future<Object?> _send(String path, List<int>? bytes) async {
    final abort = Completer<void>();
    final request =
        http.AbortableRequest(
            bytes == null ? 'GET' : 'POST',
            Uri.parse('${config.base}/$path'),
            abortTrigger: abort.future,
          )
          ..followRedirects = false
          ..headers['Accept'] = 'application/json';
    if (bytes != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.bodyBytes = bytes;
    }
    if (path != 'health' && _token != null && _token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $_token';
    }
    try {
      final response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(config.timeout);
      final code = response.statusCode;
      // No devolver cuerpos de error: podrían contener secretos reflejados.
      if (code < 200 || code >= 300) {
        throw ApiError(switch (code) {
          400 || 422 => Problem.badRequest,
          401 => Problem.unauthorized,
          403 => Problem.forbidden,
          404 => Problem.missing,
          408 || 504 => Problem.timeout,
          409 => Problem.conflict,
          413 => Problem.size,
          429 => Problem.rate,
          502 => Problem.provider,
          >= 500 => Problem.server,
          _ => Problem.response,
        }, status: code);
      }
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on TimeoutException {
      abort.complete();
      throw const ApiError(Problem.timeout);
    } on FormatException {
      throw const ApiError(Problem.json);
    } on IOException {
      throw const ApiError(Problem.connection);
    } on http.ClientException {
      throw const ApiError(Problem.connection);
    }
  }
}
