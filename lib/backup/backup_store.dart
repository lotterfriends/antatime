/// Ablage der automatischen Sicherungen (siehe `AutoBackup`): ein Name je
/// Sicherung, der Inhalt ist der übliche Export als JSON-Text.
abstract interface class BackupStore {
  Future<List<String>> names();
  Future<String> read(String name);
  Future<void> write(String name, String text);
  Future<void> delete(String name);
}
