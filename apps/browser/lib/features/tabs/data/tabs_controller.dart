import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/storage/session_storage.dart';
import '../../../core/storage/backend_storage.dart';
import '../../../core/storage/library_storage.dart';
import '../../../core/storage/reader_storage.dart';
import '../../../core/storage/offline_storage.dart';
import '../../offline/offline_controller.dart';
import '../../inpage/in_page_controller.dart';
import '../../library/library_controller.dart';
import '../../reader/reader_preferences.dart';
import '../../connection/connection_controller.dart';
import '../../translation/translation_controller.dart';
import '../../browser/data/browser_controller.dart';
import '../../browser/data/web_error_mapper.dart';
import '../domain/browser_tab.dart';

/// El mapa conserva el orden de apertura. Sólo se notifica al cambiar la
/// estructura, selección o metadatos del selector, nunca por progreso.
class TabsController extends ChangeNotifier {
  TabsController({
    TabsStorage? storage,
    TabSession? session,
    ConnectionController? backend,
  }) : _storage = storage,
       connection = backend ?? ConnectionController(),
       reader = ReaderPreferences(
         storage is ReaderStorage ? storage as ReaderStorage : null,
       ),
       library = LibraryController(
         storage is LibraryStorage ? storage as LibraryStorage : null,
       ) {
    if (storage is OfflineStorage) {
      offline = OfflineController(storage as OfflineStorage, connection);
    }
    if (session != null) {
      for (final tab in session.tabs) {
        _insert(tab.id, url: tab.lastValidUrl, title: tab.title);
      }
    }
    if (_pages.isEmpty) _insert(_newId());
    _activeTabId = _pages.containsKey(session?.activeId)
        ? session!.activeId!
        : _pages.keys.first;
  }

  static Future<TabsController> restore({required TabsStorage storage}) async {
    final backend = ConnectionController(
      storage: storage is BackendStorage ? storage as BackendStorage : null,
    );
    await backend.load();
    try {
      final session = await storage.readSession();
      final result = TabsController(
        storage: storage,
        session: session,
        backend: backend,
      );
      await result.reader.load();
      await result.library.load();
      if (session.activeId != result.activeTabId) await result._save();
      return result;
    } catch (error) {
      logNavigationError(error);
      final result = TabsController(storage: storage, backend: backend);
      await result.reader.load();
      await result.library.load();
      return result;
    }
  }

  final TabsStorage? _storage;
  final ReaderPreferences reader;
  final LibraryController library;
  OfflineController? offline;
  final ConnectionController connection;
  final _translations = <String, TranslationController>{};
  TranslationController get activeTranslation => _translations[activeTabId]!;
  final _inPage = <String, InPageController>{};
  InPageController get activeInPage => _inPage[activeTabId]!;
  final _pages = <String, BrowserController>{};
  final _lastValid = <String, String?>{};
  late String _activeTabId;
  String get activeTabId => _activeTabId;
  int get tabCount => _pages.length;
  BrowserController get activeController => _pages[activeTabId]!;
  BrowserController? controllerFor(String id) => _pages[id];
  List<BrowserTab> get tabs => [
    for (final (index, id) in _pages.keys.indexed)
      BrowserTab(id, index, _pages[id]!.state, _lastValid[id]),
  ];

  static int _sequence = 0;
  String _newId() {
    String id;
    do {
      id = 'tab_${DateTime.now().microsecondsSinceEpoch}_${++_sequence}';
    } while (_pages.containsKey(id));
    return id;
  }

  void _insert(String id, {String? url, String? title}) {
    final page = BrowserController(initialUrl: url, initialTitle: title);
    _pages[id] = page;
    _translations[id] = TranslationController(id, connection, page.extraction);
    _inPage[id] = InPageController(
      page.extraction,
      _translations[id]!,
      reader,
      library,
    );
    _lastValid[id] = url;
    var previous = page.state;
    page.addListener(() {
      final state = page.state;
      if (state.currentUrl == previous.currentUrl &&
          state.title == previous.title) {
        return;
      }
      previous = state;
      _lastValid[id] = BrowserTab.validUrl(state.currentUrl) ?? _lastValid[id];
      _changed();
    });
  }

  void addTab() {
    _activeTabId = _newId();
    _insert(activeTabId);
    _changed();
  }

  void selectTab(String id) {
    if (!_pages.containsKey(id) || id == activeTabId) return;
    _activeTabId = id;
    _changed();
  }

  /// Vuelve a la pestaña que ya muestra la dirección. Si no hay ninguna, usa
  /// la activa cuando está vacía o crea otra, sin reemplazar una página abierta.
  void open(String url) {
    final target = Uri.parse(url);
    for (final tab in tabs) {
      final current = Uri.tryParse(tab.url ?? '');
      if (current?.host == target.host && current?.path == target.path) {
        return selectTab(tab.id);
      }
    }
    if (activeController.state.currentUrl != null) addTab();
    unawaited(activeController.loadAddress(url));
  }

  void closeTab(String id) {
    final index = _pages.keys.toList().indexOf(id);
    if (index < 0) return;
    _inPage.remove(id)!.dispose();
    _translations.remove(id)!.dispose();
    unawaited(connection.storage?.removeProgress(id).catchError((Object _) {}));
    _pages.remove(id)!.dispose();
    _lastValid.remove(id);
    if (_pages.isEmpty) return addTab();
    if (id == activeTabId) {
      _activeTabId = _pages.keys.elementAt(index.clamp(0, tabCount - 1));
    }
    _changed();
  }

  void _changed() {
    unawaited(_save());
    notifyListeners();
  }

  // Serializa las escrituras para impedir que un evento anterior al cierre
  // vuelva a insertar una pestaña eliminada.
  Future<void> _pending = Future.value();
  Future<void> get flushed =>
      Future.wait([_pending, reader.flushed, library.flushed]);
  Future<void> _save() {
    final snapshot = (tabs: tabs, activeId: activeTabId);
    return _pending = _pending.then((_) async {
      try {
        await _storage?.saveSession(snapshot);
      } catch (error) {
        logNavigationError(error);
      }
    });
  }

  @override
  void dispose() {
    offline?.dispose();
    for (final page in _inPage.values) {
      page.dispose();
    }
    _inPage.clear();
    for (final job in _translations.values) {
      job.dispose();
    }
    _translations.clear();
    connection.dispose();
    for (final page in _pages.values) {
      page.dispose();
    }
    _pages.clear();
    reader.dispose();
    library.dispose();
    unawaited(flushed.then((_) async => await _storage?.close()));
    super.dispose();
  }
}
