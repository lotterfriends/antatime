import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'backup_store.dart';

BackupStore? platformBackupStore() => FileBackupStore(() async =>
    Directory('${(await getApplicationSupportDirectory()).path}/backups'));

/// Sicherungen als Dateien in einem Ordner der App.
class FileBackupStore implements BackupStore {
  FileBackupStore(this._directory);

  final Future<Directory> Function() _directory;

  Future<File> _file(String name) async =>
      File('${(await _directory()).path}/$name');

  @override
  Future<List<String>> names() async {
    final dir = await _directory();
    if (!await dir.exists()) return [];
    return [
      await for (final f in dir.list())
        if (f is File) f.uri.pathSegments.last,
    ];
  }

  @override
  Future<String> read(String name) async => (await _file(name)).readAsString();

  /// Erst vollständig schreiben, dann umbenennen: Bricht das Schreiben ab,
  /// bleibt keine halbe Sicherung unter dem richtigen Namen zurück.
  @override
  Future<void> write(String name, String text) async {
    final file = await _file(name);
    await file.parent.create(recursive: true);
    final part = File('${file.path}.part');
    try {
      await part.writeAsString(text, flush: true);
      await part.rename(file.path);
    } catch (_) {
      if (await part.exists()) await part.delete();
      rethrow;
    }
  }

  @override
  Future<void> delete(String name) async => (await _file(name)).delete();
}
