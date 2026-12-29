import 'package:flutter/foundation.dart';

import '../../core/api/api_client.dart';
import '../../core/security/token_store.dart';
import '../../core/storage/backend_storage.dart';

typedef ClientFactory = ApiClient Function(ApiConfig config, String? token);

class ConnectionController extends ChangeNotifier {
  ConnectionController({
    this.storage,
    this.vault = const TokenStore(),
    ClientFactory? factory,
  }) : _factory =
           factory ?? ((config, token) => ApiClient(config, token: token));
  final BackendStorage? storage;
  final TokenStore vault;
  final ClientFactory _factory;
  final running = <String>{};
  ApiConfig config = ApiConfig();
  int revision = 0;
  bool hasToken = false;
  bool busy = false;
  bool connected = false;
  bool? available;
  bool authorized = false;
  String? provider;
  ApiError? error;
  bool _disposed = false;

  Future<void> load() async {
    try {
      config = await storage?.readConfig() ?? ApiConfig();
      hasToken = (await vault.read(config)) != null;
    } catch (e) {
      error = e is ApiError ? e : const ApiError(Problem.storage);
    }
  }

  Future<ApiClient> client() async {
    final selected = config;
    return _factory(selected, await vault.read(selected));
  }

  Future<void> configure(
    ApiConfig next, {
    String? token,
    bool remove = false,
    bool test = false,
  }) async {
    if (busy) return;
    busy = true;
    error = null;
    connected = false;
    authorized = false;
    available = null;
    provider = null;
    notifyListeners();
    ApiClient? api;
    try {
      final changed = config.base != next.base || remove || token != null;
      if (changed && running.isNotEmpty) {
        throw const ApiError(
          Problem.busy,
          detail: 'Espera a que terminen las traducciones antes de cambiar el servidor o token.',
        );
      }
      if (remove || token != null) await vault.set(next, remove ? null : token);
      await storage?.saveConfig(next);
      config = next;
      if (changed) revision++;
      if (!_disposed) notifyListeners();
      hasToken = await vault.read(next) != null;
      if (test) {
        api = await client();
        final health = object(await api.get('health'));
        if (health['status'] != 'ok' ||
            health['service'] != 'yomitranslate-server') {
          throw const ApiError(Problem.response);
        }
        connected = true;
        final status = object(await api.get('providers/status'));
        if (status['available'] is! bool ||
            status['provider'] is! String ||
            status['model'] is! String) {
          throw const ApiError(Problem.response);
        }
        authorized = true;
        available = status['available'];
        provider = '${status['provider']} · ${status['model']}';
      }
    } catch (e) {
      error = e is ApiError ? e : const ApiError(Problem.storage);
    } finally {
      api?.close();
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
