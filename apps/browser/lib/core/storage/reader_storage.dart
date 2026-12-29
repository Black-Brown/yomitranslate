typedef ReaderSettings = ({bool bilingual, int size});

abstract interface class ReaderStorage {
  Future<ReaderSettings?> readReaderSettings();
  Future<void> saveReaderSettings(ReaderSettings settings);
}
