typedef LibraryNovel = ({
  String url,
  String? title,
  String? author,
  DateTime addedAt,
});

typedef ReadingEntry = ({
  String url,
  String novelUrl,
  String? novelTitle,
  String? title,
  int ordinal,
  int total,
  bool finished,
  DateTime readAt,
});

typedef LibraryData = ({List<LibraryNovel> novels, List<ReadingEntry> history});

/// Solo metadatos y posición: nunca textos ni traducciones.
abstract interface class LibraryStorage {
  Future<LibraryData> readLibrary();
  Future<void> saveNovel(LibraryNovel novel);
  Future<void> removeNovel(String url);
  Future<void> saveReading(ReadingEntry entry);
  Future<void> removeReading(String url);
  Future<void> clearReading();
}
