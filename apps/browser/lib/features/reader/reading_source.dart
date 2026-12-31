import 'package:flutter/foundation.dart';

import '../../core/api/api_client.dart';
import '../extraction/chapter.dart';
import '../novels/chapter_repository.dart';
import '../translation/translation_controller.dart' show Phase;

abstract interface class ReadingSource implements Listenable {
  ChapterExtractionResult? get readingChapter;
  bool get busy;
  bool get confirmed;
  int get completed;
  int get pending;
  Phase get phase;
  ApiError? get error;
  RemoteParagraph? match(ExtractedParagraph local);
  bool translating(int ordinal);
  bool failed(int ordinal);
  Future<void> readAvailable({bool refresh = false});
}
