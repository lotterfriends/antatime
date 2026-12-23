import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'models.dart';

/// Was im Kalender „Abwesenheiten“ des Geräts steht (Android, optional; nur
/// dieses Gerät). Krankheit und Notizen sind zunächst nicht dabei: Den
/// Kalender lesen auch andere Apps.
class AbsenceCalendarConfig {
  AbsenceCalendarConfig({Set<AbsenceType>? types, this.notes = false})
      : types = types ??
            {AbsenceType.vacation, AbsenceType.overtime, AbsenceType.other};

  final Set<AbsenceType> types;
  final bool notes;

  String encode() => jsonEncode({
        'types': [
          for (final t in AbsenceType.selectable)
            if (types.contains(t)) t.name,
        ],
        'notes': notes,
      });

  /// Aus dem gespeicherten Text; `null` = kein Kalender.
  static AbsenceCalendarConfig? decode(String? raw) {
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final names = json['types'] as List;
      return AbsenceCalendarConfig(
        types: {
          for (final t in AbsenceType.selectable)
            if (names.contains(t.name)) t,
        },
        notes: json['notes'] == true,
      );
    } on Object {
      return null;
    }
  }
}

/// Die Termine für den Kalender: je Abwesenheit einer, ganztägig. `end` ist
/// der Tag nach dem letzten.
List<Map<String, Object?>> absenceCalendarEvents(
    AppData data, AbsenceCalendarConfig config) {
  final chosen = [
    for (final a in [...data.absences, ...data.closures])
      if (config.types.contains(a.type)) a,
  ]..sort((a, b) {
      final c = a.from.compareTo(b.from);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
  return [
    for (final a in chosen)
      {
        'id': a.id,
        'title': a.label,
        'start': dayKey(a.from),
        'end': dayKey(DateTime(a.to.year, a.to.month, a.to.day + 1)),
        'note': config.notes && !a.isNamed && (a.note ?? '').isNotEmpty
            ? a.note
            : null,
        // Ferien und Schließzeiten sind nur eine Markierung: nicht
        // „beschäftigt“.
        'busy': !a.isClosure,
      },
  ];
}

/// Zugang zum Kalender des Geräts (AbsenceCalendar.kt).
class AbsenceCalendarService {
  AbsenceCalendarService._();
  static final instance = AbsenceCalendarService._();

  static const _native = MethodChannel('antatime/calendar');

  bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Fragt nach dem Zugriff auf den Kalender; `true`, wenn er erteilt ist.
  Future<bool> requestPermission() async =>
      await _native.invokeMethod<bool>('requestPermission') ?? false;

  /// Gleicht den Kalender mit [events] ab bzw. entfernt ihn (`null`).
  /// Liefert eine Fehlermeldung, wenn das nicht gelang, sonst `null`.
  Future<String?> apply(List<Map<String, Object?>>? events) async {
    try {
      await _native.invokeMethod<void>('apply', events);
      return null;
    } on PlatformException catch (e) {
      return e.message ?? 'Der Kalender ließ sich nicht aktualisieren';
    } on MissingPluginException {
      return null;
    }
  }
}
