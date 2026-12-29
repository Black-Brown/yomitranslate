import '../../../core/utils/url_normalizer.dart';
import '../../browser/domain/browser_state.dart';

/// Vista inmutable de una pestaña. El historial pertenece a la vista nativa.
final class BrowserTab {
  const BrowserTab(this.id, this.position, this.state, this.lastValidUrl);

  final String id;
  final int position;
  final BrowserState state;
  final String? lastValidUrl;

  String? get url => state.currentUrl;
  String? get title => state.title;
  bool get isLoading => state.isLoading;
  bool get canGoBack => state.canGoBack;
  bool get canGoForward => state.canGoForward;
  String get displayTitle =>
      title ?? Uri.tryParse(url ?? '')?.host.nonEmpty ?? 'Nueva pestaña';

  static String? validUrl(Object? raw) {
    if (raw is! String) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        !uri.hasScheme ||
        !uri.hasAuthority ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    final result = UrlNormalizer.normalize(raw);
    return result is UrlNormalizationSuccess ? result.url : null;
  }
}

extension on String {
  String? get nonEmpty => isEmpty ? null : this;
}
