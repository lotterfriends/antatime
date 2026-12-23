import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../absence_calendar.dart';
import '../app_state.dart';
import '../desktop/autostart.dart';
import '../models.dart';
import '../notification_service.dart';
import '../presence.dart';
import '../sync/sync_service.dart';
import '../tray_service.dart';
import '../update/store_update.dart';
import '../update/update_service.dart';
import '../widgets/value_tile.dart';
import 'projects_screen.dart';
import 'settings/settings_common.dart';
import 'settings/settings_pages.dart';
import 'settings/work_time_page.dart';

/// Gruppen der Übersicht: was alle Geräte teilen, was nur hier gilt, und
/// Daten und App.
enum SettingsGroup {
  shared('Für alle Geräte'),
  device('Dieses Gerät'),
  app('Daten & App');

  const SettingsGroup(this.title);
  final String title;
}

/// Die Unterseiten der Einstellungen.
enum SettingsCategory {
  workTime('Arbeitszeit & Stundenkonto', Icons.work_history_outlined,
      SettingsGroup.shared),
  bonus('Zuschläge', Icons.more_time, SettingsGroup.shared),
  labourLaw('Arbeitszeitgesetz', Icons.gavel_outlined, SettingsGroup.shared),
  holidays('Feiertage & Ferien', Icons.celebration_outlined,
      SettingsGroup.shared),
  projects('Projekte', Icons.folder_outlined, SettingsGroup.shared),
  notifications('Benachrichtigungen', Icons.notifications_outlined,
      SettingsGroup.device),
  automation('Automatik', Icons.auto_mode, SettingsGroup.device),
  appearance('Darstellung', Icons.palette_outlined, SettingsGroup.device),
  sync('Synchronisation', Icons.sync, SettingsGroup.device),
  data('Daten & Sicherung', Icons.save_outlined, SettingsGroup.app),
  about('Über AnTaTime', Icons.info_outline, SettingsGroup.app);

  const SettingsCategory(this.title, this.icon, this.group);
  final String title;
  final IconData icon;
  final SettingsGroup group;

  /// Gibt es die Seite auf diesem Gerät?
  bool get visible => switch (this) {
        notifications => notificationsSupported,
        _ => true,
      };

  Widget page() => switch (this) {
        workTime => const WorkTimeSettingsPage(),
        bonus => const BonusSettingsPage(),
        labourLaw => const LabourLawSettingsPage(),
        holidays => const HolidaySettingsPage(),
        projects => const ProjectsScreen(),
        notifications => const NotificationSettingsPage(),
        automation => const AutomationSettingsPage(),
        appearance => const AppearanceSettingsPage(),
        sync => const SyncSettingsPage(),
        data => const DataSettingsPage(),
        about => const AboutSettingsPage(),
      };

  /// Aktueller Stand für die Übersicht, z. B. „40 h · Mo–Fr“.
  String summary(AppState state) {
    final s = state.data.settings;
    return switch (this) {
      workTime => workTimeSummary(currentWorkTime(s)),
      bonus => bonusSummary(s),
      labourLaw => labourLawSummary(s),
      holidays => holidaySummary(s),
      projects => _projectsSummary(state.data),
      notifications => notificationSummary(s),
      automation => automationSummary(state),
      appearance => appearanceSummary(state),
      sync => _syncSummary(state.sync),
      data => 'Sichern, wiederherstellen, Berichte',
      about => switch ((
          UpdateService.instance.available,
          StoreUpdateService.instance.available
        )) {
          (final found?, _) => 'Version ${found.version} ist verfügbar',
          (_, true) => 'Neue Version im Play Store',
          _ => 'Updates, Version, Lizenzen',
        },
    };
  }
}

String _projectsSummary(AppData data) {
  if (!data.settings.projectBooking) return 'Aus';
  return [
    switch (data.activeProjects.length) {
      0 => 'Nur das Standardprojekt',
      1 => '1 Projekt',
      final n => '$n Projekte',
    },
    if (data.groups.length case final n when n > 0)
      n == 1 ? '1 Gruppe' : '$n Gruppen',
    if (data.archivedProjectList.length case final n when n > 0)
      '$n archiviert',
  ].join(' · ');
}

String _syncSummary(SyncService sync) {
  if (!sync.enabled) return 'Aus – Daten nur auf diesem Gerät';
  if (sync.problem case final p?) return p.title;
  final host = SyncService.wsUri(sync.url!).host;
  return switch (sync.displayStatus) {
    SyncStatus.offline => 'Keine Verbindung · $host',
    SyncStatus.connecting => 'Verbindet … · $host',
    _ => 'An · $host',
  };
}

/// Ein Eintrag der Suche: eine Einstellung und die Seite, auf der sie steht.
class _SearchEntry {
  const _SearchEntry(this.title, this.category,
      {this.keywords = '', this.visible});

  final String title;
  final SettingsCategory category;
  final String keywords;
  final bool Function()? visible;

  bool matches(String query) {
    final text = '$title ${category.title} $keywords'.toLowerCase();
    return query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .every(text.contains);
  }
}

bool _mobileNotifications() => NotificationService.instance.supported;

final _searchIndex = [
  const _SearchEntry('Arbeitszeitmodell', SettingsCategory.workTime,
      keywords: 'arbeitszeit ändern soll gültig ab'),
  const _SearchEntry('Wochenstunden', SettingsCategory.workTime,
      keywords: 'stunden woche soll'),
  const _SearchEntry('Tagesstunden', SettingsCategory.workTime,
      keywords: 'stunden tag soll je tag'),
  const _SearchEntry('Arbeitstage', SettingsCategory.workTime,
      keywords: 'wochentage montag freitag teilzeit'),
  const _SearchEntry('Startwert', SettingsCategory.workTime,
      keywords: 'stundenkonto übertrag überstunden saldo'),
  const _SearchEntry('Erfassungsbeginn', SettingsCategory.workTime,
      keywords: 'stundenkonto start datum'),
  const _SearchEntry(
      'Faktor an Abwesenheits- und freien Tagen', SettingsCategory.bonus,
      keywords: 'zuschlag feiertag wochenende urlaub sonntag'),
  const _SearchEntry('Faktor am Abend', SettingsCategory.bonus,
      keywords: 'zuschlag nacht spät uhrzeit'),
  const _SearchEntry('Faktoren addieren', SettingsCategory.bonus,
      keywords: 'zuschlag kombinieren'),
  const _SearchEntry('Hinweise nach Arbeitszeitgesetz',
      SettingsCategory.labourLaw,
      keywords: 'arbzg 10 stunden ruhezeit pause'),
  const _SearchEntry('Fehlende Pause abziehen', SettingsCategory.labourLaw,
      keywords: 'arbzg pausenabzug'),
  const _SearchEntry('Bundesland', SettingsCategory.holidays,
      keywords: 'feiertage gesetzlich'),
  const _SearchEntry('Schulferien', SettingsCategory.holidays,
      keywords: 'ferien bundesland kalender'),
  const _SearchEntry('Heiligabend und Silvester', SettingsCategory.holidays,
      keywords: 'halber feiertag weihnachten'),
  const _SearchEntry('Auf Projekte buchen', SettingsCategory.projects,
      keywords: 'projekte verwalten gruppen farben archiv kunde'),
  const _SearchEntry(
      'Start/Pause in der Benachrichtigung', SettingsCategory.notifications,
      keywords: 'benachrichtigungsbereich zeitraum statusleiste',
      visible: _mobileNotifications),
  const _SearchEntry('Animiertes Symbol', SettingsCategory.notifications,
      keywords: 'statusleiste akku', visible: _mobileNotifications),
  const _SearchEntry('Erinnerung zum Start', SettingsCategory.notifications,
      keywords: 'wecker vergessen', visible: _mobileNotifications),
  const _SearchEntry(
      'Erinnerung am Ende der Pause', SettingsCategory.notifications,
      keywords: 'weiterarbeiten mittag'),
  const _SearchEntry(
      'Erinnerung bei Erreichen der Tagesstunden', SettingsCategory.notifications,
      keywords: 'feierabend soll'),
  const _SearchEntry('Erinnerung bei Erreichen der Wochenstunden',
      SettingsCategory.notifications,
      keywords: 'feierabend soll woche'),
  const _SearchEntry('Vergessener Feierabend', SettingsCategory.notifications,
      keywords: 'erinnerung ausstempeln vergessen endzeit nachfragen'),
  const _SearchEntry('Automatische Pause', SettingsCategory.automation,
      keywords: 'mittagspause pausieren fortsetzen'),
  _SearchEntry('Arbeitsort', SettingsCategory.automation,
      keywords: 'standort geofence zone radius adresse',
      visible: () => PresenceService.instance.supported),
  _SearchEntry('Arbeits-WLAN', SettingsCategory.automation,
      keywords: 'wlan wifi netzwerk',
      visible: () => PresenceService.instance.wifiSupported),
  _SearchEntry('Abwesenheiten im Kalender', SettingsCategory.automation,
      keywords: 'google kalender termine urlaub',
      visible: () => AbsenceCalendarService.instance.supported),
  _SearchEntry('Mit dem System starten', SettingsCategory.automation,
      keywords: 'autostart programmstart zeiterfassung beginnen',
      visible: () => Autostart.instance.supported),
  const _SearchEntry('Farbschema', SettingsCategory.appearance,
      keywords: 'dunkel hell dark mode theme'),
  _SearchEntry('Symbol im Infobereich', SettingsCategory.appearance,
      keywords: 'tray taskleiste', visible: () => TrayService.supported),
  const _SearchEntry('Geräte synchronisieren', SettingsCategory.sync,
      keywords: 'sync server code schlüssel'),
  const _SearchEntry('Exportieren', SettingsCategory.data,
      keywords: 'sicherung backup json'),
  const _SearchEntry('Importieren', SettingsCategory.data,
      keywords: 'sicherung wiederherstellen backup json'),
  _SearchEntry('Automatische Sicherungen', SettingsCategory.data,
      keywords: 'backup wiederherstellen gelöscht rückgängig',
      visible: () => !kIsWeb),
  _SearchEntry('Im Google-Konto sichern', SettingsCategory.data,
      keywords: 'cloud backup neues handy gerätesicherung',
      visible: () =>
          !kIsWeb && defaultTargetPlatform == TargetPlatform.android),
  const _SearchEntry('Berichte', SettingsCategory.data,
      keywords: 'csv pdf monatsbericht projektbericht excel export'),
  const _SearchEntry('App zurücksetzen', SettingsCategory.data,
      keywords: 'löschen alles'),
  const _SearchEntry('Updates', SettingsCategory.about,
      keywords: 'version aktualisieren'),
  const _SearchEntry('Lizenzen', SettingsCategory.about,
      keywords: 'open source'),
];

/// Ab dieser Breite stehen Übersicht und Unterseite nebeneinander.
const _wideLayout = 840.0;

/// Einstellungen: eine Übersicht der Unterseiten mit ihrem aktuellen Stand,
/// gegliedert danach, ob sie für alle Geräte oder nur für dieses gelten,
/// und mit einer Suche über alle Einstellungen.
///
/// Auf breiten Bildschirmen steht die gewählte Unterseite rechts daneben.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _search = TextEditingController();
  SettingsCategory _selected = SettingsCategory.workTime;
  bool _wide = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _open(SettingsCategory c) {
    if (_wide) {
      setState(() => _selected = c);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => c.page()));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      _wide = constraints.maxWidth >= _wideLayout;
      final overview = _Overview(
        search: _search,
        selected: _wide ? _selected : null,
        onOpen: _open,
      );
      if (!_wide) return overview;
      return Row(
        children: [
          SizedBox(width: 360, child: overview),
          const VerticalDivider(width: 1),
          Expanded(
            child: KeyedSubtree(
                key: ValueKey(_selected), child: _selected.page()),
          ),
        ],
      );
    });
  }
}

class _Overview extends StatefulWidget {
  const _Overview(
      {required this.search, required this.selected, required this.onOpen});

  final TextEditingController search;

  /// Die rechts angezeigte Unterseite (nur auf breiten Bildschirmen).
  final SettingsCategory? selected;
  final ValueChanged<SettingsCategory> onOpen;

  @override
  State<_Overview> createState() => _OverviewState();
}

class _OverviewState extends State<_Overview> {
  @override
  void initState() {
    super.initState();
    widget.search.addListener(_changed);
  }

  @override
  void dispose() {
    widget.search.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final query = widget.search.text.trim();
    return Scaffold(
      appBar: AppBar(title: const Text('Einstellungen')),
      body: ListenableBuilder(
        listenable: Listenable.merge([
          state.sync,
          UpdateService.instance,
          StoreUpdateService.instance,
        ]),
        builder: (context, _) => ListView(
          padding: const EdgeInsets.only(bottom: 8),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: SearchBar(
                controller: widget.search,
                hintText: 'Einstellungen durchsuchen',
                leading: const Icon(Icons.search),
                elevation: const WidgetStatePropertyAll(0),
                trailing: [
                  if (query.isNotEmpty)
                    IconButton(
                      tooltip: 'Suche leeren',
                      icon: const Icon(Icons.close),
                      onPressed: widget.search.clear,
                    ),
                ],
              ),
            ),
            if (query.isNotEmpty)
              ..._results(query)
            else ...[
              if (updateAvailable) _updateBanner(context),
              for (final g in SettingsGroup.values) ...[
                SettingsSection(g.title),
                for (final c in SettingsCategory.values)
                  if (c.group == g && c.visible)
                    c == SettingsCategory.projects
                        ? _ProjectsTile(
                            state: state,
                            selected: widget.selected == c,
                            onOpen: () => widget.onOpen(c),
                          )
                        : _CategoryTile(
                            category: c,
                            summary: c.summary(state),
                            selected: widget.selected == c,
                            badge: c == SettingsCategory.about &&
                                updateAvailable,
                            onTap: () => widget.onOpen(c),
                          ),
              ],
              const AppVersionInfo(),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _results(String query) {
    final hits = [
      for (final e in _searchIndex)
        if (e.category.visible &&
            (e.visible?.call() ?? true) &&
            e.matches(query))
          e,
    ];
    if (hits.isEmpty) {
      return [
        const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: Text('Keine passende Einstellung')),
        ),
      ];
    }
    return [
      for (final e in hits)
        ListTile(
          leading: Icon(e.category.icon),
          title: Text(e.title),
          subtitle: Text(e.category.title),
          selected: widget.selected == e.category,
          onTap: () => widget.onOpen(e.category),
        ),
    ];
  }

  Widget _updateBanner(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final found = UpdateService.instance.available;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Card(
        color: scheme.primaryContainer,
        margin: EdgeInsets.zero,
        child: ListTile(
          leading: Icon(Icons.system_update_alt,
              color: scheme.onPrimaryContainer),
          title: Text(
              found != null
                  ? 'AnTaTime ${found.version} ist verfügbar'
                  : 'Neue Version im Play Store',
              style: TextStyle(color: scheme.onPrimaryContainer)),
          trailing:
              Icon(Icons.chevron_right, color: scheme.onPrimaryContainer),
          onTap: () => widget.onOpen(SettingsCategory.about),
        ),
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.category,
    required this.summary,
    required this.selected,
    required this.onTap,
    this.badge = false,
  });

  final SettingsCategory category;
  final String summary;
  final bool selected;
  final bool badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ValueTile(
        leading: Badge(isLabelVisible: badge, child: Icon(category.icon)),
        title: Text(category.title),
        subtitle: Text(summary, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: const Icon(Icons.chevron_right),
        keepTrailing: true,
        selected: selected,
        onTap: onTap,
      );
}

/// Projekte: Ein Tipp öffnet „Projekte verwalten“ (ausgeschaltet schaltet
/// er sie vorher ein), der Schalter rechts schaltet nur ein und aus.
class _ProjectsTile extends StatelessWidget {
  const _ProjectsTile(
      {required this.state, required this.selected, required this.onOpen});

  final AppState state;
  final bool selected;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final on = state.data.settings.projectBooking;
    return ValueTile(
      leading: const Icon(Icons.folder_outlined),
      title: const Text('Projekte'),
      subtitle: Text(SettingsCategory.projects.summary(state),
          maxLines: 1, overflow: TextOverflow.ellipsis),
      selected: selected,
      keepTrailing: true,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 32, child: VerticalDivider()),
          Switch(
            value: on,
            onChanged: (v) => v
                ? changeSettings(context, (x) => x.projectBooking = true)
                : disableProjects(context),
          ),
        ],
      ),
      onTap: () async {
        if (!on) await changeSettings(context, (x) => x.projectBooking = true);
        onOpen();
      },
    );
  }
}
