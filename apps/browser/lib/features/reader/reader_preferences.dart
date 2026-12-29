import 'package:flutter/foundation.dart';

import '../../core/storage/reader_storage.dart';

class ReaderPreferences extends ChangeNotifier {
  ReaderPreferences(this._storage);
  final ReaderStorage? _storage;
  ReaderSettings _value = (bilingual: true, size: 18);
  ReaderSettings get value => _value;
  bool storageError = false;
  bool _closed = false;
  Future<void> _pending = Future.value();
  Future<void> get flushed => _pending;

  Future<void> load() async {
    try {
      _value = await _storage?.readReaderSettings() ?? _value;
    } catch (_) {
      storageError = true;
    }
  }

  void update({bool? bilingual, int? size}) {
    final next = (
      bilingual: bilingual ?? value.bilingual,
      size: (size ?? value.size).clamp(14, 32),
    );
    if (next == value) return;
    _value = next;
    _pending = _pending.then((_) async {
      var failed = false;
      try {
        await _storage?.saveReaderSettings(next);
      } catch (_) {
        failed = true;
      }
      if (!_closed && failed != storageError) {
        storageError = failed;
        notifyListeners();
      }
    });
    notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
