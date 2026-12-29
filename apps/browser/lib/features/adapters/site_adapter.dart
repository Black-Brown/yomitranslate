import '../extraction/chapter.dart';

enum PageKind { external, home, search, novel, episode, other }

typedef Evaluate = Future<Object?> Function(String script);

/// `ok`, `reset` (la página no tiene estado) o `changed`.
typedef PageReply = ({String status, List<int> failed});

abstract interface class SiteAdapter {
  PageKind classify(Uri url);
  String get hint;
  Uri canonical(Uri url);
  Future<bool> ready(Uri url, Evaluate evaluate);
  Future<ChapterExtractionResult> extract(Uri url, Evaluate evaluate);

  /// Muestra traducciones junto a los párrafos de la página original.
  Future<PageReply?> apply(
    Uri url,
    Evaluate evaluate,
    Map<String, Object?> data,
  );
}

class AdapterRegistry {
  const AdapterRegistry(this.adapters);
  final List<SiteAdapter> adapters;

  SiteAdapter? match(Uri? url) => url == null
      ? null
      : adapters
            .where((adapter) => adapter.classify(url) != PageKind.external)
            .firstOrNull;
}
