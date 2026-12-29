import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../api/api_client.dart';

/// Una clave por base HTTPS. Cambiar el destino no transfiere el token.
class TokenStore {
  const TokenStore();
  static const _vault = FlutterSecureStorage();
  String _key(ApiConfig config) =>
      'ytb_${sha256.convert(utf8.encode(config.base))}';
  Future<String?> read(ApiConfig config) async {
    try {
      return await _vault.read(key: _key(config));
    } catch (_) {
      throw const ApiError(Problem.secure);
    }
  }

  Future<void> set(ApiConfig config, String? value) async {
    final token = value?.trim() ?? '';
    if (token.isNotEmpty && !RegExp(r'^[!-~]+$').hasMatch(token)) {
      throw const ApiError(
        Problem.badRequest,
        detail: 'Introduce solo el token, sin espacios ni prefijo Bearer.',
      );
    }
    try {
      if (token.isEmpty) {
        await _vault.delete(key: _key(config));
      } else {
        await _vault.write(key: _key(config), value: token);
      }
    } catch (_) {
      throw const ApiError(Problem.secure);
    }
  }
}
