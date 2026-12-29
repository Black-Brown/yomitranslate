import '../../features/tabs/domain/browser_tab.dart';

/// Persistencia local de la sesión del navegador.
///
/// En YTB-01 solo se guarda la última URL visitada. La interfaz se conserva
/// intacta para mantener la compatibilidad del controlador básico; YTB-02
/// amplía el contrato mediante [TabsStorage].
abstract interface class SessionStorage {
  /// Devuelve la última URL guardada, o `null` si no existe.
  Future<String?> readLastUrl();

  /// Guarda (o reemplaza) la última URL visitada.
  Future<void> writeLastUrl(String url);
}

typedef TabSession = ({List<BrowserTab> tabs, String? activeId});

abstract interface class TabsStorage implements SessionStorage {
  Future<TabSession> readSession();
  Future<void> saveSession(TabSession session);
  Future<void> close();
}
