import 'package:antatime/app_state.dart';
import 'package:antatime/presence.dart';
import 'package:antatime/presence_events.dart';
import 'package:antatime/repository.dart';
import 'package:antatime/widgets/presence_tiles.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  group('PresenceConfig', () {
    test('leer: nichts aktiv, nichts zu speichern', () {
      final c = PresenceConfig();
      expect(c.isEmpty, isTrue);
      expect(c.active, isFalse);
      expect(c.encode(), isNull);
      expect(PresenceConfig.decode(null).isEmpty, isTrue);
      expect(PresenceConfig.decode('kaputt').isEmpty, isTrue);
    });

    test('Ort ohne Reaktion wird nicht überwacht', () {
      final c = PresenceConfig(latitude: 52.52, longitude: 13.405);
      expect(c.hasPlace, isTrue);
      expect(c.placeActive, isFalse);
      c.placeLeave = PresenceAction.notify;
      expect(c.placeActive, isTrue);
      expect(c.wifiActive, isFalse);
    });

    test('übersteht Speichern und Laden', () {
      final c = PresenceConfig(
        latitude: -33.86,
        longitude: 151.21,
        radius: 300,
        address: 'Beispielweg 3, Sydney',
        placeEnter: PresenceAction.auto,
        placeLeave: PresenceAction.notify,
        ssid: 'Büro WLAN',
        wifiEnter: PresenceAction.notify,
        wifiLeave: PresenceAction.auto,
      );
      final back = PresenceConfig.decode(c.encode());
      expect(back.toJson(), c.toJson());
      expect(back.latitude, -33.86);
      expect(back.radius, 300);
      expect(back.address, 'Beispielweg 3, Sydney');
      expect(back.placeEnter, PresenceAction.auto);
      expect(back.ssid, 'Büro WLAN');
      expect(back.wifiLeave, PresenceAction.auto);
    });

    test('ungültige Angaben fallen weg', () {
      final c = PresenceConfig.fromJson({
        'latitude': 95,
        'longitude': 10,
        'placeEnter': 'auto',
        'radius': 5,
        'ssid': '  ',
        'wifiEnter': 'auto',
      });
      expect(c.hasPlace, isFalse);
      expect(c.placeEnter, PresenceAction.off);
      expect(c.radius, PresenceConfig.minRadius);
      expect(c.hasWifi, isFalse);
      expect(c.wifiEnter, PresenceAction.off);
      expect(PresenceAction.byName('unbekannt'), PresenceAction.off);
    });
  });

  test('Koordinaten lesen und anzeigen', () {
    expect(parseCoordinate(' 52,52 '), 52.52);
    expect(parseCoordinate('-0.5'), -0.5);
    expect(parseCoordinate('abc'), isNull);
    expect(formatCoordinate(13.405), '13,40500');
    expect(formatPlace(52.52, 13.405), '52,52000° N, 13,40500° O');
    expect(formatPlace(-33.86, -70.5), '33,86000° S, 70,50000° W');
    expect(formatRadius(150), '150 m');
    expect(formatRadius(1500), '1,5 km');
    expect(formatRadius(2000), '2 km');
  });

  test('iOS: was beim Betreten und Verlassen geschieht', () {
    final c = PresenceConfig(
      latitude: 52.52,
      longitude: 13.405,
      placeEnter: PresenceAction.auto,
      placeLeave: PresenceAction.notify,
    );
    PresenceOutcome outcome({required bool enter, required bool running}) =>
        presenceOutcome(c, enter: enter, running: running);
    expect(outcome(enter: true, running: false), PresenceOutcome.act);
    // Läuft schon bzw. läuft gar nicht: nichts zu tun.
    expect(outcome(enter: true, running: true), PresenceOutcome.nothing);
    expect(outcome(enter: false, running: true), PresenceOutcome.ask);
    expect(outcome(enter: false, running: false), PresenceOutcome.nothing);
    c.placeEnter = PresenceAction.off;
    expect(outcome(enter: true, running: false), PresenceOutcome.nothing);
    // Ohne Arbeitsort nie.
    expect(
        presenceOutcome(PresenceConfig(ssid: 'Büro'),
            enter: true, running: false),
        PresenceOutcome.nothing);
  });

  group('Einstellungen', () {
    const channel = MethodChannel('antatime/presence');
    late List<String> calls;
    late Map<String, Object?> status;
    late AppState state;

    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      calls = [];
      status = {
        'fine': false,
        'background': false,
        'locationEnabled': true,
        'playServices': true,
        'notifications': true,
        'backgroundInSettings': true,
      };
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'status') calls.add(call.method);
        switch (call.method) {
          case 'status':
            return status;
          case 'requestForeground':
            status['fine'] = true;
            return true;
          case 'requestBackground':
            status['background'] = true;
            return true;
          case 'currentWifi':
            return 'Büro';
          case 'geocode':
            return switch (call.arguments) {
              'Musterstraße 1, Berlin' => [
                  {
                    'latitude': 52.52,
                    'longitude': 13.405,
                    'label': 'Musterstraße 1, 10115 Berlin',
                  },
                ],
              'Hauptstraße' => [
                  {'latitude': 48.1, 'longitude': 11.5, 'label': 'Hauptstraße, München'},
                  {'latitude': 50.9, 'longitude': 6.9, 'label': 'Hauptstraße, Köln'},
                ],
              _ => <Object?>[],
            };
          default:
            return null;
        }
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    Future<void> open(WidgetTester tester, PresenceConfig config) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      await tester.runAsync(() async {
        final repo = Repository();
        state = AppState(repo, await repo.load());
      });
      state.presence = config;
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: PresenceTiles())),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('ohne Arbeitsort und WLAN: keine Reaktionen, keine Frage',
        (tester) async {
      await open(tester, PresenceConfig());
      expect(find.text('Arbeitsort'), findsOneWidget);
      expect(find.text('Arbeits-WLAN'), findsOneWidget);
      expect(find.text('Beim Betreten'), findsNothing);
      expect(find.text('Beim Verbinden'), findsNothing);
      expect(calls, isEmpty);
    });

    testWidgets('Einschalten erklärt erst und fragt dann nach dem Standort',
        (tester) async {
      await open(tester, PresenceConfig(latitude: 52.52, longitude: 13.405));
      await tester.tap(find.text('Beim Betreten'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Automatisch starten'));
      await tester.pumpAndSettle();

      // Erst die Erklärung – das System wurde noch nicht gefragt.
      expect(find.text('Standort für den Arbeitsort'), findsOneWidget);
      // Googles Vorgabe: Daten, Zweck und „auch bei geschlossener App“.
      expect(
          find.textContaining('AnTaTime verwendet Standortdaten, um zu '
              'erkennen, wann du deinen Arbeitsort betrittst'),
          findsOneWidget);
      expect(
          find.textContaining(
              'auch wenn die App geschlossen ist oder nicht verwendet wird'),
          findsOneWidget);
      expect(find.textContaining('bleiben auf diesem Gerät'), findsOneWidget);
      expect(find.textContaining('Immer zulassen'), findsOneWidget);
      expect(calls, isEmpty);
      expect(state.presence.placeEnter, PresenceAction.off);

      await tester.tap(find.text('Zustimmen'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(calls, ['requestForeground', 'requestBackground', 'apply']);
      expect(state.presence.placeEnter, PresenceAction.auto);
      expect(find.text('Automatisch starten'), findsOneWidget);
    });

    testWidgets('Abbrechen der Erklärung: keine Frage, nichts eingeschaltet',
        (tester) async {
      await open(tester, PresenceConfig(ssid: 'Büro'));
      await tester.tap(find.text('Beim Trennen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Benachrichtigen').last);
      await tester.pumpAndSettle();
      expect(find.text('Standort für das Arbeits-WLAN'),
          findsOneWidget);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      expect(state.presence.wifiLeave, PresenceAction.off);
    });

    testWidgets('verweigert: bleibt aus', (tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'status') calls.add(call.method);
        return call.method == 'status' ? status : false;
      });
      await open(tester, PresenceConfig(latitude: 52.52, longitude: 13.405));
      await tester.tap(find.text('Beim Verlassen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Automatisch beenden'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Zustimmen'));
      await tester.pumpAndSettle();
      expect(calls, ['requestForeground']);
      expect(state.presence.placeLeave, PresenceAction.off);
      expect(find.textContaining('Genauer Standort'), findsOneWidget);
    });

    testWidgets('schon erlaubt: ohne Erklärung; Ausschalten fragt nie',
        (tester) async {
      status['fine'] = true;
      status['background'] = true;
      await open(tester, PresenceConfig(ssid: 'Büro'));
      await tester.tap(find.text('Beim Verbinden'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Benachrichtigen').last);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(find.text('Zustimmen'), findsNothing);
      expect(calls, ['apply']);
      expect(state.presence.wifiEnter, PresenceAction.notify);

      status['fine'] = false;
      status['background'] = false;
      calls.clear();
      await tester.tap(find.text('Beim Verbinden'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nichts tun'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(calls, ['apply']);
      expect(state.presence.wifiEnter, PresenceAction.off);
    });

    testWidgets('iOS: nur der Arbeitsort, mit den Worten von iOS',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      status['backgroundInSettings'] = false;
      await open(tester, PresenceConfig(latitude: 52.52, longitude: 13.405));
      expect(find.text('Arbeitsort'), findsOneWidget);
      expect(find.text('Arbeits-WLAN'), findsNothing);
      await tester.tap(find.text('Beim Betreten'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Benachrichtigen').last);
      await tester.pumpAndSettle();
      expect(find.text('Standort für den Arbeitsort'), findsOneWidget);
      expect(find.textContaining('Immer erlauben'), findsOneWidget);
      expect(find.textContaining('Android'), findsNothing);
      expect(find.textContaining('Google'), findsNothing);
      expect(calls, isEmpty);
      await tester.tap(find.text('Zustimmen'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(calls, ['requestForeground', 'requestBackground', 'apply']);
      expect(state.presence.placeEnter, PresenceAction.notify);

      // Die laufende App bekommt das Ereignis von iOS: Frage statt Start.
      await tester.runAsync(() => state.presenceEvent(true));
      expect(state.isRunning, isFalse);
      state.presence.placeEnter = PresenceAction.auto;
      await tester.runAsync(() async {
        await state.setPresence(state.presence);
        await state.presenceEvent(true);
      });
      expect(state.isRunning, isTrue);
      state.presence.placeLeave = PresenceAction.auto;
      await tester.runAsync(() async {
        await state.setPresence(state.presence);
        await state.presenceEvent(false);
      });
      expect(state.isRunning, isFalse);
      expect(state.stoppedToday, isTrue);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('Arbeitsort über eine Adresse – ohne Berechtigung',
        (tester) async {
      await open(tester, PresenceConfig());
      await tester.tap(find.text('Arbeitsort'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Ortsdienst von Google'), findsOneWidget);
      final address = find.widgetWithText(TextField, 'Adresse');

      await tester.enterText(address, 'Nirgendwo 99');
      await tester.tap(find.byIcon(Icons.search));
      await tester.pumpAndSettle();
      expect(find.text('Zu dieser Adresse wurde nichts gefunden'),
          findsOneWidget);

      // Mehrere Treffer: auswählen.
      await tester.enterText(address, 'Hauptstraße');
      await tester.tap(find.byIcon(Icons.search));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hauptstraße, Köln'));
      await tester.pumpAndSettle();
      expect(find.text('50,90000'), findsOneWidget);

      // Ein Treffer: wird gleich übernommen.
      await tester.enterText(address, 'Musterstraße 1, Berlin');
      await tester.tap(find.byIcon(Icons.search));
      await tester.pumpAndSettle();
      expect(find.text('52,52000'), findsOneWidget);
      expect(find.text('13,40500'), findsOneWidget);
      await tester.tap(find.text('Speichern'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();

      expect(calls, ['geocode', 'geocode', 'geocode', 'apply']);
      expect(state.presence.latitude, 52.52);
      expect(state.presence.address, 'Musterstraße 1, 10115 Berlin');
      expect(find.textContaining('Musterstraße 1, 10115 Berlin · Radius'),
          findsOneWidget);

      // Koordinaten von Hand geändert: Die Adresse gilt nicht mehr.
      await tester.tap(find.text('Arbeitsort'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextField, 'Breitengrad'), '52,6');
      await tester.tap(find.text('Speichern'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(state.presence.address, isNull);
      expect(find.textContaining('52,60000° N'), findsOneWidget);
    });

    testWidgets('WLAN von Hand eintragen braucht keine Berechtigung',
        (tester) async {
      await open(tester, PresenceConfig());
      await tester.tap(find.text('Arbeits-WLAN'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), ' Firma-Intern ');
      await tester.tap(find.text('Speichern'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(calls, ['apply']);
      expect(state.presence.ssid, 'Firma-Intern');
      expect(find.text('Beim Verbinden'), findsOneWidget);
    });
  });
}
