import 'dart:async';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/browser_failure.dart';
import '../../tabs/data/tabs_controller.dart';
import '../../connection/connection_screen.dart';
import '../../extraction/extraction_panel.dart';
import '../../inpage/in_page_bar.dart';
import '../../library/library_screen.dart';
import '../../offline/offline_screen.dart';
import '../../tabs/domain/browser_tab.dart';
import '../data/browser_controller.dart';
import '../data/web_error_mapper.dart';
import '../data/web_view_bridge.dart';
import '../domain/browser_state.dart';

/// Pantalla principal del navegador: barra de direcciones, WebViews y controles.
class BrowserScreen extends StatefulWidget {
  const BrowserScreen({
    super.key,
    required this.tabsController,
    required this.version,
    this.webViewBuilder,
  });

  final TabsController tabsController;
  final String version;
  final Widget Function(BrowserController)? webViewBuilder;

  @override
  State<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends State<BrowserScreen> {
  final _addressController = TextEditingController();
  final _addressFocus = FocusNode();
  final _views = <String, Widget>{};
  bool _syncingAddress = false;

  TabsController get _tabs => widget.tabsController;
  BrowserController get _controller => _tabs.activeController;

  @override
  void initState() {
    super.initState();
    _addressController.text = _controller.state.addressInput;
    _tabs.addListener(_onTabsChanged);
    _attachToActiveController();
  }

  BrowserController? _listenedController;

  void _attachToActiveController() {
    final next = _controller;
    if (identical(_listenedController, next)) {
      return;
    }
    _listenedController?.removeListener(_onControllerChanged);
    _listenedController = next;
    next.addListener(_onControllerChanged);
    _addressController.text = next.state.addressInput;
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTabsChanged);
    _listenedController?.removeListener(_onControllerChanged);
    _addressController.dispose();
    _addressFocus.dispose();
    _tabs.dispose();
    super.dispose();
  }

  void _onTabsChanged() {
    _views.removeWhere((id, _) => _tabs.controllerFor(id) == null);
    _attachToActiveController();
    if (mounted) {
      setState(() {});
    }
  }

  void _onControllerChanged() {
    final state = _controller.state;
    if (!_addressFocus.hasFocus &&
        _addressController.text != state.addressInput) {
      _syncingAddress = true;
      _addressController.text = state.addressInput;
      _syncingAddress = false;
    }
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _submitAddress() async {
    _addressFocus.unfocus();
    await _controller.loadAddress(_addressController.text);
  }

  Future<NavigationActionPolicy> _shouldOverrideUrlLoading(
    InAppWebViewController controller,
    NavigationAction action,
  ) async {
    final uri = action.request.url;
    final scheme = uri?.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') {
      return NavigationActionPolicy.CANCEL;
    }
    return NavigationActionPolicy.ALLOW;
  }

  @override
  Widget build(BuildContext context) {
    final state = _controller.state;
    final theme = Theme.of(context);
    final isStopEnabled = state.isLoading && _controller.hasBridge;

    return Scaffold(
      body: SafeArea(
        top: true,
        bottom: false,
        child: Column(
          children: [
            _buildTopBar(context, state, theme, isStopEnabled),
            _buildProgressBar(state),
            Expanded(child: _buildContent(context, state, theme)),
            if (state.hasPage) InPageBar(_tabs.activeInPage),
            _buildBottomBar(state, theme),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(
    BuildContext context,
    BrowserState state,
    ThemeData theme,
    bool isStopEnabled,
  ) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
      color: theme.colorScheme.surface,
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _addressController,
              focusNode: _addressFocus,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.go,
              autocorrect: false,
              enableSuggestions: false,
              autofillHints: const [AutofillHints.url],
              onSubmitted: (_) => unawaited(_submitAddress()),
              onChanged: (_) {
                if (!_syncingAddress) {
                  _controller.clearAddressError();
                }
              },
              decoration: InputDecoration(
                hintText: 'Introduce una dirección web',
                errorText: state.addressError,
                prefixIcon: const Icon(Icons.public_outlined),
                isDense: true,
                filled: true,
                fillColor: theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.5,
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: theme.colorScheme.primary),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: isStopEnabled ? 'Detener carga' : 'Cargar dirección',
            icon: Icon(isStopEnabled ? Icons.close : Icons.arrow_forward),
            onPressed: isStopEnabled ? _controller.stopLoading : _submitAddress,
          ),
        ],
      ),
    );
  }

  Widget _buildProgressBar(BrowserState state) {
    if (!state.isLoading) {
      return const SizedBox.shrink();
    }
    return LinearProgressIndicator(
      minHeight: 3,
      value: state.loadProgress <= 0 ? null : state.loadProgress,
    );
  }

  Widget _buildContent(
    BuildContext context,
    BrowserState state,
    ThemeData theme,
  ) {
    final tabs = _tabs.tabs;
    final children = <Widget>[
      for (final tab in tabs)
        Offstage(
          key: ValueKey(tab.id),
          offstage: tab.id != _tabs.activeTabId,
          child: ExcludeFocus(
            excluding: tab.id != _tabs.activeTabId,
            child: _buildTabContent(tab, theme),
          ),
        ),
    ];
    return Stack(
      children: [
        ...children,
        if (state.failure != null && state.hasPage)
          _buildErrorOverlay(state.failure!),
      ],
    );
  }

  Widget _buildTabContent(BrowserTab tab, ThemeData theme) {
    final controller = _tabs.controllerFor(tab.id);
    if (controller == null) {
      return const SizedBox.shrink();
    }
    final state = controller.state;
    if (state.showEmptyState) {
      return _buildEmptyState(theme);
    }
    if (state.failure != null && !state.hasPage) {
      return _buildErrorState(state.failure!, theme);
    }
    // La instancia vive montada hasta quitar su Offstage del Stack.
    return _views.putIfAbsent(
      tab.id,
      () =>
          widget.webViewBuilder?.call(controller) ??
          InAppWebView(
            key: ValueKey(tab.id),
            initialUrlRequest: state.currentUrl == null
                ? null
                : URLRequest(url: WebUri(state.currentUrl!)),
            initialSettings: _webViewSettings,
            onWebViewCreated: (webViewController) {
              controller.extraction.attach(
                (script) =>
                    webViewController.evaluateJavascript(source: script),
              );
              controller.attachBridge(InAppWebViewBridge(webViewController));
            },
            onUpdateVisitedHistory: (_, url, _) =>
                controller.handleVisitedHistory(url?.toString()),
            onLoadStart: (webViewController, url) =>
                controller.handleLoadStart(url?.toString()),
            onProgressChanged: (webViewController, progress) =>
                controller.handleProgressChanged(progress),
            onTitleChanged: (webViewController, title) =>
                controller.handleTitleChanged(title),
            onLoadStop: (webViewController, url) =>
                unawaited(controller.handleLoadStop(url?.toString())),
            onReceivedError: (webViewController, request, error) {
              if (request.isForMainFrame ?? true) {
                controller.handleReceivedError(
                  url: request.url.toString(),
                  failure: mapWebResourceError(error),
                  isForMainFrame: true,
                );
              }
            },
            onReceivedHttpError: (webViewController, request, errorResponse) {
              final status = errorResponse.statusCode;
              if ((request.isForMainFrame ?? true) &&
                  status != null &&
                  status >= 400) {
                controller.handleReceivedError(
                  url: request.url.toString(),
                  failure: mapHttpStatusFailure(
                    status,
                    errorResponse.reasonPhrase,
                  ),
                  isForMainFrame: true,
                );
              }
            },
            shouldOverrideUrlLoading: _shouldOverrideUrlLoading,
          ),
    );
  }

  Widget _buildEmptyState(ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.travel_explore_outlined,
              size: 64,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              'YomiTranslate Browser',
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Introduce una dirección arriba para abrir una página web.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton.tonalIcon(
              onPressed: _openLibrary,
              icon: const Icon(Icons.menu_book),
              label: const Text('Biblioteca e historial'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState(BrowserFailure failure, ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off_outlined,
              size: 56,
              color: theme.colorScheme.error,
            ),
            const SizedBox(height: 16),
            Text(
              failure.message,
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            if (failure.detail != null) ...[
              const SizedBox(height: 8),
              Text(
                failure.detail!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _retry,
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorOverlay(BrowserFailure failure) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: SafeArea(
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.errorContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  failure.toString(),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ),
              ),
              TextButton(onPressed: _retry, child: const Text('Reintentar')),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _retry() async {
    final url = _controller.state.currentUrl;
    if (url == null) {
      await _submitAddress();
      return;
    }
    if (_controller.hasBridge) {
      await _controller.reload();
    } else {
      await _controller.loadUrl(url);
    }
  }

  Widget _buildBottomBar(BrowserState state, ThemeData theme) {
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            IconButton(
              tooltip: 'Atrás',
              icon: const Icon(Icons.arrow_back),
              onPressed: state.canGoBack ? _controller.goBack : null,
            ),
            IconButton(
              tooltip: 'Adelante',
              icon: const Icon(Icons.arrow_forward),
              onPressed: state.canGoForward ? _controller.goForward : null,
            ),
            const Spacer(),
            if (state.hasPage)
              ExtractionButton(
                controller: _controller.extraction,
                job: _tabs.activeTranslation,
                preferences: _tabs.reader,
                library: _tabs.library,
              ),
            _buildTabsButton(theme),
            IconButton(
              tooltip: 'Recargar',
              icon: const Icon(Icons.refresh),
              onPressed: state.hasPage ? _controller.reload : null,
            ),
            PopupMenuButton<String>(
              tooltip: 'Opciones',
              onSelected: (value) => _onMenuSelected(value),
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: 'library',
                  child: Text('Biblioteca e historial'),
                ),
                PopupMenuItem(
                  value: 'address',
                  child: Text('Ir a la barra de direcciones'),
                ),
                PopupMenuItem(value: 'reload', child: Text('Recargar página')),
                PopupMenuItem(
                  value: 'server',
                  child: Text('Servidor y conexión'),
                ),
                PopupMenuItem(value: 'about', child: Text('Acerca de')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabsButton(ThemeData theme) {
    final count = _tabs.tabCount;
    return IconButton(
      tooltip: 'Pestañas ($count)',
      onPressed: _openTabSwitcher,
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          const Icon(Icons.layers_outlined),
          Positioned(
            right: -8,
            top: -6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$count',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openTabSwitcher() async {
    FocusScope.of(context).unfocus();
    final selectedAction = await showModalBottomSheet<_TabAction>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) {
        return AnimatedBuilder(
          animation: _tabs,
          builder: (context, _) {
            final tabs = _tabs.tabs;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: Text('Pestañas (${tabs.length})'),
                  trailing: TextButton.icon(
                    onPressed: () =>
                        Navigator.pop(context, const _TabAction.newTab()),
                    icon: const Icon(Icons.add),
                    label: const Text('Nueva'),
                  ),
                ),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: tabs.length,
                    itemBuilder: (context, index) {
                      final tab = tabs[index];
                      final active = tab.id == _tabs.activeTabId;
                      return ListTile(
                        selected: active,
                        leading: Icon(
                          active ? Icons.check_circle : Icons.tab_outlined,
                          color: active
                              ? Theme.of(context).colorScheme.primary
                              : null,
                        ),
                        title: Text(
                          tab.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          tab.url ?? 'Página en blanco',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: IconButton(
                          tooltip: 'Cerrar pestaña',
                          icon: const Icon(Icons.close),
                          onPressed: () =>
                              Navigator.pop(context, _TabAction.close(tab.id)),
                        ),
                        onTap: () =>
                            Navigator.pop(context, _TabAction.select(tab.id)),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
              ],
            );
          },
        );
      },
    );

    if (!mounted || selectedAction == null) {
      return;
    }
    switch (selectedAction.type) {
      case _TabActionType.select:
        _tabs.selectTab(selectedAction.tabId!);
      case _TabActionType.close:
        _tabs.closeTab(selectedAction.tabId!);
      case _TabActionType.newTab:
        _tabs.addTab();
        _addressFocus.requestFocus();
    }
  }

  Future<void> _openLibrary() async {
    FocusScope.of(context).unfocus();
    final url = await Navigator.push(
      context,
      MaterialPageRoute<String>(
        builder: (_) => LibraryScreen(
          _tabs.library,
          downloads: _tabs.offline == null
              ? null
              : Downloads(_tabs.offline!, _tabs.reader, _tabs.library),
        ),
      ),
    );
    if (mounted && url != null) _tabs.open(url);
  }

  Future<void> _onMenuSelected(String value) async {
    switch (value) {
      case 'library':
        await _openLibrary();
      case 'address':
        _addressFocus.requestFocus();
        _addressController.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _addressController.text.length,
        );
      case 'reload':
        await _controller.reload();
      case 'server':
        await Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => ConnectionScreen(_tabs.connection),
          ),
        );
      case 'about':
        if (!mounted) return;
        showAboutDialog(
          context: context,
          applicationName: 'YomiTranslate Browser',
          applicationVersion: widget.version,
          children: const [
            Text('Navegador Android basado en WebView.'),
            Text('Sesión web compartida entre pestañas del mismo perfil.'),
          ],
        );
    }
  }

  static InAppWebViewSettings get _webViewSettings => InAppWebViewSettings(
    javaScriptEnabled: true,
    domStorageEnabled: true,
    databaseEnabled: true,
    cacheEnabled: true,
    thirdPartyCookiesEnabled: true,
    javaScriptCanOpenWindowsAutomatically: false,
    allowFileAccess: false,
    allowContentAccess: false,
    allowFileAccessFromFileURLs: false,
    allowUniversalAccessFromFileURLs: false,
    mixedContentMode: MixedContentMode.MIXED_CONTENT_COMPATIBILITY_MODE,
    safeBrowsingEnabled: true,
    useWideViewPort: true,
    supportZoom: true,
    builtInZoomControls: true,
    displayZoomControls: false,
    mediaPlaybackRequiresUserGesture: true,
    incognito: false,
  );
}

enum _TabActionType { select, close, newTab }

class _TabAction {
  const _TabAction.select(String this.tabId) : type = _TabActionType.select;
  const _TabAction.close(String this.tabId) : type = _TabActionType.close;
  const _TabAction.newTab() : tabId = null, type = _TabActionType.newTab;

  final String? tabId;
  final _TabActionType type;
}
