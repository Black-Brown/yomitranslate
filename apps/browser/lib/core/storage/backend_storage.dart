import '../api/api_client.dart';

abstract interface class BackendStorage {
  Future<ApiConfig> readConfig();
  Future<void> saveConfig(ApiConfig config);
  Future<Json?> readProgress(String tab);
  Future<void> saveProgress(String tab, Json values);
  Future<void> removeProgress(String tab);
}
