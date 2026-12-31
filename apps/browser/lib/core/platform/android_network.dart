import 'package:flutter/services.dart';

/// Indica red validada por Android, no disponibilidad del backend.
abstract final class AndroidNetwork {
  static const events = EventChannel('yomitranslate/network');
  static Stream<bool> get changes =>
      events.receiveBroadcastStream().map((v) => v == true).distinct();
}
