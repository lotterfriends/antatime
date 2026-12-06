import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'update_service.dart';

/// Play-Store-Variante (`--flavor play`): Hinweis, wenn im Play Store eine
/// neuere Version bereitsteht, mit direktem Weg zum Aktualisieren.
///
/// Die App lädt und installiert hier nichts selbst (siehe [UpdateService]
/// für die Variante ohne Store) – sie fragt nur den Play Store auf dem
/// Gerät (AppUpdate.kt unter android/app/src/play) und übergibt an ihn.
class StoreUpdateService extends ChangeNotifier {
  StoreUpdateService({bool? supported, DateTime Function()? now})
      : supported = supported ??
            (appFlavor == 'play' &&
                !kIsWeb &&
                defaultTargetPlatform == TargetPlatform.android),
        _now = now ?? DateTime.now;

  static final instance = StoreUpdateService();

  static const _native = MethodChannel('antatime/update');

  /// Frühestens nach dieser Zeit wird beim Zurückkehren in die App erneut
  /// gefragt.
  static const interval = Duration(hours: 6);

  /// Nur in der aus dem Play Store installierbaren Variante.
  final bool supported;
  final DateTime Function() _now;

  /// Steht im Play Store eine neuere Version bereit?
  bool available = false;

  DateTime? _lastCheck;
  bool _checking = false;

  /// Fragt den Play Store, falls die letzte Abfrage lange genug her ist
  /// (beim Start und jedes Mal, wenn die App wieder sichtbar wird).
  Future<void> checkIfDue() async {
    final last = _lastCheck;
    if (last != null && _now().difference(last).abs() < interval) return;
    await check();
  }

  Future<void> check() async {
    if (!supported || _checking) return;
    _checking = true;
    try {
      final found = await _native.invokeMethod<bool>('storeCheck') ?? false;
      _lastCheck = _now();
      if (found != available) {
        available = found;
        notifyListeners();
      }
    } on PlatformException catch (e) {
      // Etwa nicht aus dem Play Store installiert (Entwicklungs-Build) oder
      // gerade kein Netz: dann eben kein Hinweis.
      debugPrint('Play-Update: ${e.message}');
    } on MissingPluginException {
      // Ohne native Seite (Tests).
    } finally {
      _checking = false;
    }
  }

  /// Startet das Update über den Play Store (oder öffnet dort den Eintrag
  /// der App).
  Future<void> update() async {
    if (!supported) return;
    try {
      await _native.invokeMethod<void>('storeUpdate');
    } on PlatformException catch (e) {
      debugPrint('Play-Update: ${e.message}');
    } on MissingPluginException {
      // Ohne native Seite (Tests).
    }
  }
}
