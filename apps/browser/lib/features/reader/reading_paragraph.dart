import '../extraction/chapter.dart';
import '../translation/translation_controller.dart';

enum ReadingStatus { translated, pending, translating, failed }

/// Vista efímera de una fila. El UUID remoto nunca sustituye al ID local.
class ReadingParagraph {
  ReadingParagraph._(this.original, this.translation, this.status);
  final ExtractedParagraph original;
  final String? translation;
  final ReadingStatus status;

  factory ReadingParagraph.from(
    ExtractedParagraph original,
    TranslationController job,
  ) {
    final text = job.match(original)?.translation;
    final ordinal = original.ordinal;
    final status = text != null
        ? ReadingStatus.translated
        : job.translating(ordinal)
        ? ReadingStatus.translating
        : job.failed(ordinal)
        ? ReadingStatus.failed
        : ReadingStatus.pending;
    return ReadingParagraph._(original, text, status);
  }
}
