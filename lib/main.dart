import 'dart:async';
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import 'app_state.dart';
import 'click_cursor.dart';
import 'desktop/autostart.dart';
import 'desktop/desktop_notifications.dart';
import 'home_widget.dart';
import 'notification_service.dart';
import 'presence_events.dart';
import 'repository.dart';
import 'screens/absences_screen.dart';
import 'screens/history_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/setup_screen.dart';
import 'screens/today_screen.dart';
import 'tray_service.dart';
import 'update/store_update.dart';
import 'update/update_service.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final autostarted = await Autostart.instance.launchedAtStartup(args);
  // Autostart auf diese Programmdatei umstellen, falls sie verschoben wurde.
  await Autostart.instance.refresh();
  await initializeDateFormatting('de_DE');
  final repo = Repository();
  // Vor dem Laden: Danach liegen womöglich schon Standardwerte vor.
  final setupPending = await repo.setupPending();
  final data = await repo.load();
  await NotificationService.instance.init();
  await NotificationService.instance.update(data);
  await TrayService.ensureInitialized();
  final state = AppState(repo, data)..setupPending = setupPending;
  // Vor dem Sync: Er könnte Löschungen von anderen Geräten bringen.
  unawaited(state.backupIfDue());
  final syncStarted = state.sync.start();
  await state.loadDeviceSettings();
  // Desktop: Steuerung über den Infobereich (Tray)
  await TrayService.instance.attach(state);
  runApp(
    ChangeNotifierProvider.value(
      value: state,
      child: const AnTaTimeApp(),
    ),
  );
  // Android/Linux ohne Store: nach Updates suchen (lib/update/)
  UpdateService.instance.quit = TrayService.instance.quit;
  unawaited(UpdateService.instance.start());
  // Play-Store-Variante: Hinweis, wenn der Store eine neuere Version hat
  unawaited(StoreUpdateService.instance.checkIfDue());
  // Desktop: Benachrichtigung beim Erreichen der Tagesstunden
  await DesktopNotifications.instance.watchTarget(state);
  // Desktop: Zeiterfassung beim Programmstart beginnen, falls eingestellt –
  // vor der Startfrage, die dann entfällt.
  // Wartet dafür kurz auf den Sync (siehe autoStartTracking).
  await syncStarted;
  // Android: Wurde die App vom Hintergrund-Sync gestartet, wartet dieser
  // auf den ersten Abgleich (siehe BackgroundSyncWorker.kt).
  unawaited(state.sync
      .waitUntilSynced(const Duration(seconds: 30))
      .then((_) => NotificationService.instance.reportSynced()));
  if (Autostart.instance.supported) await state.autoStartTracking();
  if (autostarted) await _afterAutostart(state);
  if (Autostart.instance.supported) {
    unawaited(_afterLateSync(state, autostarted: autostarted));
  }
}

/// iOS: Der Arbeitsort wurde betreten (`enter`) oder verlassen, während
/// keine Oberfläche lief – gestartet von WorkPlace (AppDelegate.swift) in
/// einer eigenen Engine.
@pragma('vm:entry-point')
Future<void> presenceBackground(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await presenceEventInBackground(enter: args.contains('enter'));
}

/// iOS: Start/Pause im Widget auf dem Startbildschirm, während keine
/// Oberfläche lief – gestartet von HomeWidgetChannel
/// (ios/Runner/HomeWidgetChannel.swift) in einer eigenen Engine.
@pragma('vm:entry-point')
Future<void> widgetBackground(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await homeWidgetToggleInBackground();
}

/// Lief beim Start noch eine Arbeitszeit vom Vortag und kam der Sync nicht
/// rechtzeitig (langsames Netz nach dem Hochfahren), wurde weder automatisch
/// gestartet noch gefragt. Sobald der Sync da ist, wird das nachgeholt.
Future<void> _afterLateSync(AppState state, {required bool autostarted}) async {
  if (!await state.waitForStaleRunningSync(const Duration(minutes: 30))) {
    return;
  }
  if (await state.autoStartTracking(syncWait: Duration.zero)) return;
  if (autostarted) await DesktopNotifications.instance.show(state);
}

/// Nach dem Start mit dem System: nur im Infobereich bleiben (falls aktiv)
/// und per Benachrichtigung fragen, ob die Zeiterfassung beginnen soll
/// (entfällt, wenn sie bereits automatisch gestartet wurde).
///
/// Linux/Windows zeigen das Fenster bei `--autostart` nicht von selbst an.
Future<void> _afterAutostart(AppState state) async {
  if (TrayService.supported) {
    if (state.data.settings.showNotification) {
      await windowManager.hide();
    } else {
      await windowManager.show();
    }
  }
  await DesktopNotifications.instance.show(state);
}

class AnTaTimeApp extends StatelessWidget {
  const AnTaTimeApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF00796B);
    final themeMode = context.select((AppState s) => s.themeMode);
    return MaterialApp(
      title: 'AnTaTime',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      theme: withClickCursors(ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: seed),
      )),
      darkTheme: withClickCursors(ThemeData(
        colorScheme:
            ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.dark),
      )),
      locale: const Locale('de', 'DE'),
      supportedLocales: const [Locale('de', 'DE')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      // Uhrzeiten immer im 24-Stunden-Format: Die Zifferblätter folgen dem
      // deutschen Gebietsschema, die Tastatureingabe der Zeitauswahl aber nur
      // dieser Einstellung – im Web ist sie aus, dort galt „22“ als ungültig
      // und „01“ wurde zu 13:00.
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  static const _settingsIndex = 3;

  int _index = 0;

  final _updates = UpdateService.instance;
  final _store = StoreUpdateService.instance;

  /// Auf das Update im Play Store wurde schon per Snackbar hingewiesen.
  bool _storeAnnounced = false;

  /// Version, auf die schon per Snackbar hingewiesen wurde.
  String? _announced;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _updates.addListener(_onUpdates);
    _store.addListener(_onUpdates);
    // Allererster Start: kurz einrichten (siehe SetupScreen).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) SetupScreen.showIfPending(context);
    });
  }

  @override
  void dispose() {
    _updates.removeListener(_onUpdates);
    _store.removeListener(_onUpdates);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _showForgottenStop();
      _announceUpdate();
      _announceStoreUpdate();
      unawaited(_store.checkIfDue());
    }
  }

  /// Frage nach vergessenem Feierabend, für die schon zur Startseite
  /// gewechselt wurde.
  DateTime? _forgottenShown;

  /// Beim Öffnen (z. B. über die Benachrichtigung) einmal je Frage zur
  /// Startseite wechseln – dort steht der Vorschlag.
  void _showForgottenStop() {
    final state = context.read<AppState>();
    final stop = state.forgotten;
    if (stop == null ||
        !stop.dueAt(DateTime.now()) ||
        stop.askAt == _forgottenShown) {
      return;
    }
    _forgottenShown = stop.askAt;
    setState(() => _index = 0);
  }

  void _onUpdates() {
    if (!mounted) return;
    // Punkt an „Einstellungen“
    setState(() {});
    _announceUpdate();
    _announceStoreUpdate();
  }

  /// Play-Store-Variante: weist einmal je Programmlauf auf die neuere
  /// Version hin, mit direktem Weg zum Aktualisieren. Danach bleiben der
  /// Punkt an „Einstellungen“ und der Hinweis dort.
  void _announceStoreUpdate() {
    if (!_store.available || _storeAnnounced || !mounted) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    _storeAnnounced = true;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: const Text('Im Play Store gibt es eine neue Version von AnTaTime'),
      duration: const Duration(seconds: 10),
      action: SnackBarAction(label: 'Aktualisieren', onPressed: _store.update),
    ));
  }

  /// Weist einmal je Version auf ein Update hin – erst, wenn die App zu
  /// sehen ist (sie läuft auch im Hintergrund bzw. im Infobereich).
  void _announceUpdate() {
    final found = _updates.available;
    if (found == null || found.version == _announced || !mounted) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    _announced = found.version;
    if (_index == _settingsIndex) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('AnTaTime ${found.version} ist verfügbar'),
      duration: const Duration(seconds: 10),
      action: SnackBarAction(
        label: 'Anzeigen',
        onPressed: () => setState(() => _index = _settingsIndex),
      ),
    ));
  }

  static const _pages = [
    TodayScreen(),
    HistoryScreen(),
    AbsencesScreen(),
    SettingsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _index, children: [
        for (var i = 0; i < _pages.length; i++)
          _PageGate(active: i == _index, child: _pages[i]),
      ]),
      // Die NavigationBar lässt den Cursor nicht einstellen.
      bottomNavigationBar: ClickCursorArea(
        child: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: (i) => setState(() => _index = i),
          destinations: [
            const NavigationDestination(
                icon: Icon(Icons.timer_outlined), label: 'Heute'),
            const NavigationDestination(
                icon: Icon(Icons.calendar_month), label: 'Verlauf'),
            const NavigationDestination(
                icon: Icon(Icons.beach_access_outlined), label: 'Abwesend'),
            NavigationDestination(
                icon: Badge(
                  isLabelVisible:
                      _updates.available != null || _store.available,
                  child: const Icon(Icons.settings_outlined),
                ),
                label: 'Einstellungen'),
          ],
        ),
      ),
    );
  }
}

/// Nur die sichtbare Seite folgt den Änderungen von [AppState] (u. a. jede
/// Sekunde bei laufender Zeit). Die übrigen bleiben erhalten (Scroll-
/// position, Auswahl), bauen sich aber erst beim Zurückwechseln neu auf –
/// sonst würden alle vier Seiten samt Berechnungen sekündlich neu erstellt.
class _PageGate extends StatefulWidget {
  const _PageGate({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<_PageGate> createState() => _PageGateState();
}

class _PageGateState extends State<_PageGate> {
  @override
  Widget build(BuildContext context) {
    return InheritedProvider<AppState>.value(
      value: context.read<AppState>(),
      startListening: (element, value) {
        void listener() {
          if (mounted && widget.active) element.markNeedsNotifyDependents();
        }

        value.addListener(listener);
        return () => value.removeListener(listener);
      },
      // Neu aufgebaut wird das Tor nur beim Seitenwechsel: Die nun sichtbare
      // Seite holt dabei nach, was sie verpasst hat.
      updateShouldNotify: (_, _) => widget.active,
      child: widget.child,
    );
  }
}
