import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Was beim Erreichen bzw. Verlassen der Arbeit geschehen soll.
enum PresenceAction {
  /// Nichts (Standard).
  off,

  /// Per Benachrichtigung fragen, ob gestartet bzw. beendet werden soll.
  notify,

  /// Die Zeiterfassung von selbst starten bzw. beenden.
  auto;

  static PresenceAction byName(Object? name) =>
      values.where((v) => v.name == name).firstOrNull ?? off;
}

/// Arbeitsort (Koordinaten mit Radius) und Arbeits-WLAN samt dem, was beim
/// Betreten/Verlassen bzw. Verbinden/Trennen geschehen soll (Android; unter
/// iOS nur der Arbeitsort).
///
/// Alles ist optional. Gilt nur für dieses Gerät: Die Angaben werden weder
/// synchronisiert noch exportiert – insbesondere verlassen die Koordinaten
/// das Gerät nicht. Die Zone überwacht das System, damit es auch bei
/// geschlossener App funktioniert (Android: Presence.kt, iOS: WorkPlace in
/// AppDelegate.swift mit lib/presence_events.dart).
class PresenceConfig {
  PresenceConfig({
    this.latitude,
    this.longitude,
    this.radius = defaultRadius,
    this.address,
    this.placeEnter = PresenceAction.off,
    this.placeLeave = PresenceAction.off,
    this.ssid,
    this.wifiEnter = PresenceAction.off,
    this.wifiLeave = PresenceAction.off,
  });

  static const defaultRadius = 150;

  /// Kleinere Zonen erkennt Android kaum verlässlich (die Ortung ist in
  /// Gebäuden oft nur auf einige Dutzend Meter genau).
  static const minRadius = 50;
  static const maxRadius = 5000;

  /// Mittelpunkt des Arbeitsorts in Grad; beide `null` = nicht festgelegt.
  double? latitude;
  double? longitude;

  /// Radius der Zone in Metern.
  int radius;

  /// Adresse, aus der die Koordinaten stammen – nur zur Anzeige; `null`,
  /// wenn sie von Hand oder vom Standort des Geräts kommen.
  String? address;
  PresenceAction placeEnter;
  PresenceAction placeLeave;

  /// Name des Arbeits-WLANs; `null` = nicht festgelegt.
  String? ssid;
  PresenceAction wifiEnter;
  PresenceAction wifiLeave;

  bool get hasPlace => latitude != null && longitude != null;
  bool get hasWifi => ssid != null;

  /// Wird der Arbeitsort überwacht?
  bool get placeActive =>
      hasPlace &&
      (placeEnter != PresenceAction.off || placeLeave != PresenceAction.off);

  /// Wird das Arbeits-WLAN überwacht?
  bool get wifiActive =>
      hasWifi &&
      (wifiEnter != PresenceAction.off || wifiLeave != PresenceAction.off);

  /// Braucht eine der eingeschalteten Funktionen Benachrichtigungen? (Auch
  /// der automatische Start/Stopp weist darauf hin.)
  bool get active => placeActive || wifiActive;

  bool get isEmpty => !hasPlace && !hasWifi;

  PresenceConfig copy() => PresenceConfig.fromJson(toJson());

  Map<String, dynamic> toJson() => {
        if (hasPlace) ...{
          'latitude': latitude,
          'longitude': longitude,
          'radius': radius,
          'address': ?address,
          'placeEnter': placeEnter.name,
          'placeLeave': placeLeave.name,
        },
        if (hasWifi) ...{
          'ssid': ssid,
          'wifiEnter': wifiEnter.name,
          'wifiLeave': wifiLeave.name,
        },
      };

  factory PresenceConfig.fromJson(Map<String, dynamic> json) {
    final lat = (json['latitude'] as num?)?.toDouble();
    final lng = (json['longitude'] as num?)?.toDouble();
    final place = validCoordinates(lat, lng);
    final ssid = (json['ssid'] as String?)?.trim();
    final wifi = ssid != null && ssid.isNotEmpty;
    return PresenceConfig(
      latitude: place ? lat : null,
      longitude: place ? lng : null,
      radius: ((json['radius'] as num?)?.round() ?? defaultRadius)
          .clamp(minRadius, maxRadius),
      address: place ? json['address'] as String? : null,
      placeEnter:
          place ? PresenceAction.byName(json['placeEnter']) : PresenceAction.off,
      placeLeave:
          place ? PresenceAction.byName(json['placeLeave']) : PresenceAction.off,
      ssid: wifi ? ssid : null,
      wifiEnter:
          wifi ? PresenceAction.byName(json['wifiEnter']) : PresenceAction.off,
      wifiLeave:
          wifi ? PresenceAction.byName(json['wifiLeave']) : PresenceAction.off,
    );
  }

  /// Aus dem gespeicherten Text; bei Unlesbarem die leere Einstellung.
  factory PresenceConfig.decode(String? raw) {
    if (raw == null) return PresenceConfig();
    try {
      return PresenceConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      return PresenceConfig();
    }
  }

  /// Gespeicherter Text; `null`, wenn nichts festgelegt ist.
  String? encode() => isEmpty ? null : jsonEncode(toJson());

  static bool validCoordinates(double? latitude, double? longitude) =>
      latitude != null &&
      longitude != null &&
      latitude.isFinite &&
      longitude.isFinite &&
      latitude.abs() <= 90 &&
      longitude.abs() <= 180;
}

/// Liest eine Koordinate in Grad, mit Punkt oder Komma („52,52“).
double? parseCoordinate(String text) {
  final value = double.tryParse(text.trim().replaceAll(',', '.'));
  return value != null && value.isFinite ? value : null;
}

/// Koordinate für Eingabefelder: fünf Nachkommastellen (etwa ein Meter).
String formatCoordinate(double value) =>
    value.toStringAsFixed(5).replaceAll('.', ',');

/// Arbeitsort zur Anzeige, z. B. „52,52000° N, 13,40500° O“.
String formatPlace(double latitude, double longitude) =>
    '${formatCoordinate(latitude.abs())}° ${latitude < 0 ? 'S' : 'N'}, '
    '${formatCoordinate(longitude.abs())}° ${longitude < 0 ? 'W' : 'O'}';

/// Radius zur Anzeige, z. B. „150 m“ oder „1,5 km“.
String formatRadius(int meters) {
  if (meters < 1000) return '$meters m';
  final km = (meters / 1000).toStringAsFixed(meters % 1000 == 0 ? 0 : 1);
  return '${km.replaceAll('.', ',')} km';
}

/// Was das System gerade erlaubt (PresenceChannel.kt, AppDelegate.swift).
class PresenceStatus {
  const PresenceStatus({
    this.fine = false,
    this.background = false,
    this.locationEnabled = false,
    this.playServices = false,
    this.notifications = false,
    this.backgroundInSettings = false,
  });

  factory PresenceStatus.fromMap(Map<Object?, Object?> map) => PresenceStatus(
        fine: map['fine'] == true,
        background: map['background'] == true,
        locationEnabled: map['locationEnabled'] == true,
        playServices: map['playServices'] == true,
        notifications: map['notifications'] == true,
        backgroundInSettings: map['backgroundInSettings'] == true,
      );

  /// Genauer Standort, solange die App benutzt wird.
  final bool fine;

  /// Standort auch im Hintergrund („Immer zulassen“).
  final bool background;

  /// Ist der Standort des Geräts eingeschaltet?
  final bool locationEnabled;

  /// Google-Play-Dienste vorhanden (für die Zone um den Arbeitsort).
  final bool playServices;
  final bool notifications;

  /// Ab Android 11 erteilt man den Zugriff im Hintergrund auf einer Seite
  /// der Einstellungen statt in einem Dialog.
  final bool backgroundInSettings;

  /// Alles da, damit es auch bei geschlossener App funktioniert.
  bool get permitted => fine && background;
}

/// Ein zu einer Adresse gefundener Ort.
typedef PresenceAddress = ({double latitude, double longitude, String label});

/// Ein vom Gerät bestimmter Standort.
typedef PresenceLocation = ({double latitude, double longitude, double accuracy});

class PresenceException implements Exception {
  PresenceException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Zugang zur nativen Seite (Android, iOS): Berechtigungen, aktueller Standort,
/// aktuelles WLAN und das Anwenden der Einstellungen.
class PresenceService {
  PresenceService._();
  static final instance = PresenceService._();

  static const _native = MethodChannel('antatime/presence');

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get isIOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// Den Arbeitsort gibt es unter Android und iOS: Nur dort kann die App im
  /// Hintergrund auf das Betreten und Verlassen reagieren.
  bool get supported => _isAndroid || isIOS;

  /// Das Arbeits-WLAN gibt es nur unter Android – iOS meldet Apps weder das
  /// Verbinden noch das Trennen.
  bool get wifiSupported => _isAndroid;

  /// iOS meldet das Betreten (`true`) bzw. Verlassen des Arbeitsorts an die
  /// laufende App (Android wertet nativ aus, siehe Presence.kt).
  void listen(Future<void> Function(bool enter) onEvent) {
    if (!isIOS) return;
    _native.setMethodCallHandler((call) async {
      if (call.method != 'event') throw MissingPluginException();
      await onEvent(call.arguments == true);
    });
  }

  Future<PresenceStatus> status() async {
    if (!supported) return const PresenceStatus();
    final map = await _native.invokeMethod<Map<Object?, Object?>>('status');
    return PresenceStatus.fromMap(map ?? const {});
  }

  /// Fragt nach dem genauen Standort; `true`, wenn er erteilt ist.
  Future<bool> requestForeground() async =>
      await _native.invokeMethod<bool>('requestForeground') ?? false;

  /// Fragt nach dem Standort im Hintergrund (erst nach
  /// [requestForeground] möglich); `true`, wenn er erteilt ist.
  Future<bool> requestBackground() async =>
      await _native.invokeMethod<bool>('requestBackground') ?? false;

  Future<void> openAppSettings() =>
      _native.invokeMethod<void>('openAppSettings');

  Future<void> openLocationSettings() =>
      _native.invokeMethod<void>('openLocationSettings');

  /// Bestimmt einmalig den Standort des Geräts.
  Future<PresenceLocation> currentLocation() async {
    try {
      final map =
          await _native.invokeMethod<Map<Object?, Object?>>('currentLocation');
      final lat = (map?['latitude'] as num?)?.toDouble();
      final lng = (map?['longitude'] as num?)?.toDouble();
      if (lat == null || lng == null) {
        throw PresenceException('Der Standort ließ sich nicht bestimmen');
      }
      return (
        latitude: lat,
        longitude: lng,
        accuracy: (map?['accuracy'] as num?)?.toDouble() ?? 0,
      );
    } on PlatformException catch (e) {
      throw PresenceException(
          e.message ?? 'Der Standort ließ sich nicht bestimmen');
    }
  }

  /// Sucht die Koordinaten zu einer Adresse. Dafür fragt das Gerät den
  /// Ortsdienst des Systems (Android: in der Regel Google, iOS: Apple) –
  /// die Adresse wird also dorthin gesendet. Leer, wenn nichts passt.
  Future<List<PresenceAddress>> geocode(String address) async {
    try {
      final list =
          await _native.invokeMethod<List<Object?>>('geocode', address.trim());
      return [
        for (final entry in list ?? const [])
          if (entry
              case {
                'latitude': final num lat,
                'longitude': final num lng,
                'label': final String label,
              })
            (latitude: lat.toDouble(), longitude: lng.toDouble(), label: label),
      ];
    } on PlatformException catch (e) {
      throw PresenceException(
          e.message ?? 'Die Adresse ließ sich nicht nachschlagen');
    }
  }

  /// Name des verbundenen WLANs; `null`, wenn keins verbunden ist oder
  /// Android den Namen nicht nennt.
  Future<String?> currentWifi() => _native.invokeMethod<String>('currentWifi');

  /// Übergibt die Einstellungen der nativen Seite, die Zone und
  /// WLAN-Beobachtung passend einrichtet oder abbaut. Liefert eine
  /// Fehlermeldung, wenn das nicht gelang, sonst `null`.
  Future<String?> apply(PresenceConfig config) async {
    if (!supported) return null;
    try {
      return await _native.invokeMethod<String>('apply', config.encode());
    } on PlatformException catch (e) {
      return e.message ?? 'Die Einstellung ließ sich nicht anwenden';
    } on MissingPluginException {
      return null;
    }
  }
}
