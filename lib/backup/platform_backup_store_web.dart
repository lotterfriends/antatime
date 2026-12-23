import 'backup_store.dart';

/// Im Browser gibt es keine automatischen Sicherungen: Sie lägen im selben,
/// knapp bemessenen `localStorage` wie die Daten – wäre er voll, ließen sich
/// auch neue Arbeitszeiten nicht mehr speichern.
BackupStore? platformBackupStore() => null;
