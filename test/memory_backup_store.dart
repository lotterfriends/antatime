import 'dart:io';

import 'package:antatime/backup/backup_store.dart';

/// Sicherungen im Speicher statt als Dateien.
class MemoryBackupStore implements BackupStore {
  final files = <String, String>{};

  /// Schreiben schlägt fehl, als wäre kein Platz mehr.
  bool full = false;

  @override
  Future<List<String>> names() async => files.keys.toList();
  @override
  Future<String> read(String name) async => files[name]!;
  @override
  Future<void> write(String name, String text) async {
    if (full) throw const FileSystemException('Kein Platz');
    files[name] = text;
  }

  /// Lässt sich nicht löschen (z. B. gerade geöffnet).
  final locked = <String>{};

  @override
  Future<void> delete(String name) async {
    if (locked.contains(name)) throw const FileSystemException('Gesperrt');
    files.remove(name);
  }
}
