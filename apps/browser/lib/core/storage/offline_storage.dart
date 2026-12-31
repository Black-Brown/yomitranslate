import '../../features/offline/offline_book.dart';

abstract interface class OfflineStorage {
  Future<List<OfflineBook>> offlineBooks();
  Future<void> saveCatalog(OfflineBook book);
  Future<OfflineChapter?> offlineChapter(String base, String id);
  Future<void> saveOffline(OfflineChapter chapter);
  Future<void> deleteOffline(String base, String novelId, {String? chapterId});
}
