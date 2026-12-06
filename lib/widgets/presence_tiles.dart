import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../notification_service.dart';
import '../presence.dart';
import 'value_tile.dart';

/// Wofür eine Berechtigung gebraucht wird – bestimmt die Erklärung davor.
enum _Purpose {
  /// Zone um den Arbeitsort überwachen (auch im Hintergrund).
  place,

  /// Einmalig den Standort als Arbeitsort übernehmen.
  locate,

  /// Arbeits-WLAN erkennen (auch im Hintergrund).
  wifi,

  /// Einmalig den Namen des verbundenen WLANs übernehmen.
  wifiName,
}

/// Einstellungen → „Arbeitsort“ und „Arbeits-WLAN“ (Android; unter iOS nur
/// der Arbeitsort): Zone bzw. WLAN festlegen und wählen, was beim
/// Betreten/Verlassen geschieht.
///
/// Nach der Standortberechtigung wird erst gefragt, wenn eine der
/// Funktionen eingeschaltet (oder der aktuelle Standort bzw. das aktuelle
/// WLAN übernommen) wird – und erst nach einer Erklärung, wofür sie
/// gebraucht wird.
class PresenceTiles extends StatefulWidget {
  const PresenceTiles({super.key, this.service});

  /// Für Tests; sonst [PresenceService.instance].
  final PresenceService? service;

  @override
  State<PresenceTiles> createState() => _PresenceTilesState();
}

class _PresenceTilesState extends State<PresenceTiles>
    with WidgetsBindingObserver {
  PresenceService get _service => widget.service ?? PresenceService.instance;

  bool get _ios => _service.isIOS;

  /// Wie das System die Erlaubnis für den Hintergrund nennt.
  String get _always => _ios ? '„Immer“' : '„Immer zulassen“';

  /// Zuletzt abgefragter Stand der Berechtigungen (für den Warnhinweis).
  PresenceStatus? _status;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Zurück aus den Android-Einstellungen: Berechtigungen neu ansehen.
    if (state == AppLifecycleState.resumed) _refreshStatus();
  }

  Future<void> _refreshStatus() async {
    try {
      final status = await _service.status();
      if (mounted) setState(() => _status = status);
    } on Exception {
      // Ohne native Seite (Tests): kein Hinweis.
    }
  }

  void _say(String text, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        duration: Duration(seconds: action == null ? 4 : 10),
        action: action,
      ));
  }

  Future<void> _save(PresenceConfig config) async {
    final error = await context.read<AppState>().setPresence(config);
    await _refreshStatus();
    if (error != null) _say(error);
  }

  Future<void> _reapply() async {
    if (mounted) await _save(context.read<AppState>().presence);
  }

  /// Erklärt, wofür die Standortberechtigung gebraucht wird, und fragt
  /// danach. Ist schon alles erteilt, entfällt beides. Liefert `true`, wenn
  /// die für [purpose] nötigen Berechtigungen da sind.
  Future<bool> _ensurePermission(_Purpose purpose) async {
    final background = purpose == _Purpose.place || purpose == _Purpose.wifi;
    var status = await _service.status();
    if (!mounted) return false;
    if (purpose == _Purpose.place && !status.playServices) {
      _say('Der Arbeitsort braucht die Google-Play-Dienste, die auf diesem '
          'Gerät fehlen.');
      return false;
    }
    if (!status.fine || (background && !status.background)) {
      final go = await showDialog<bool>(
        context: context,
        builder: (c) =>
            _PermissionDialog(purpose: purpose, status: status, ios: _ios),
      );
      if (go != true || !mounted) return false;
      if (!status.fine && !await _service.requestForeground()) {
        _denied('Ohne die Berechtigung „Genauer Standort“ geht das nicht.');
        return false;
      }
      if (background && !status.background && !await _service.requestBackground()) {
        _denied('Dafür muss der Standortzugriff auf $_always stehen – '
            'sonst erfährt AnTaTime nichts, solange die App geschlossen ist.');
        return false;
      }
      status = await _service.status();
      if (mounted) setState(() => _status = status);
    }
    if (!status.locationEnabled) {
      _say(
        _ios
            ? 'Die Ortungsdienste sind ausgeschaltet – solange erkennt iOS den '
                'Arbeitsort nicht.'
            : 'Der Standort des Geräts ist ausgeschaltet – solange erkennt '
                'Android weder den Arbeitsort noch den Namen des WLANs.',
        action: SnackBarAction(
            label: 'Einschalten', onPressed: _service.openLocationSettings),
      );
      // Zum Übernehmen von Standort oder WLAN-Namen muss er jetzt an sein.
      if (!background) return false;
    }
    return true;
  }

  void _denied(String text) => _say(text,
      action: SnackBarAction(
          label: 'Einstellungen', onPressed: _service.openAppSettings));

  /// Schaltet eine Reaktion um; beim Einschalten erst erklären und fragen.
  Future<void> _setAction(
    _Purpose purpose,
    PresenceAction action,
    void Function(PresenceConfig c) change,
  ) async {
    final state = context.read<AppState>();
    if (action != PresenceAction.off) {
      if (!await _ensurePermission(purpose)) return;
      // Fragen wie Hinweise kommen als Benachrichtigung.
      await NotificationService.instance.requestPermission();
      if (!mounted) return;
    }
    final config = state.presence.copy();
    change(config);
    await _save(config);
  }

  Future<void> _editPlace(PresenceConfig current) async {
    final result = await showDialog<_PlaceResult>(
      context: context,
      builder: (c) => _PlaceDialog(
        current: current,
        locate: () async {
          if (!await _ensurePermission(_Purpose.locate)) return null;
          return _service.currentLocation();
        },
        search: _service.geocode,
        provider: _ios ? 'Apple' : 'Google',
      ),
    );
    if (result == null || !mounted) return;
    final config = context.read<AppState>().presence.copy();
    if (result.remove) {
      config
        ..latitude = null
        ..longitude = null
        ..address = null
        ..placeEnter = PresenceAction.off
        ..placeLeave = PresenceAction.off;
    } else {
      config
        ..latitude = result.latitude
        ..longitude = result.longitude
        ..address = result.address
        ..radius = result.radius;
    }
    await _save(config);
  }

  Future<void> _editWifi(PresenceConfig current) async {
    final result = await showDialog<_WifiResult>(
      context: context,
      builder: (c) => _WifiDialog(
        current: current.ssid,
        detect: () async {
          if (!await _ensurePermission(_Purpose.wifiName)) return null;
          final name = await _service.currentWifi();
          if (name == null) {
            _say('Das Gerät ist mit keinem WLAN verbunden (oder Android nennt '
                'dessen Namen nicht).');
          }
          return name;
        },
      ),
    );
    if (result == null || !mounted) return;
    final config = context.read<AppState>().presence.copy();
    if (result.ssid == null) {
      config
        ..ssid = null
        ..wifiEnter = PresenceAction.off
        ..wifiLeave = PresenceAction.off;
    } else {
      config.ssid = result.ssid;
    }
    await _save(config);
  }

  Future<void> _pickAction({
    required String title,
    required PresenceAction current,
    required String auto,
    required String hint,
    required _Purpose purpose,
    required void Function(PresenceConfig c, PresenceAction a) change,
  }) async {
    final picked = await showDialog<PresenceAction>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(title),
        children: [
          RadioGroup<PresenceAction>(
            groupValue: current,
            onChanged: (v) => Navigator.pop(c, v),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const RadioListTile<PresenceAction>(
                  value: PresenceAction.off,
                  title: Text('Nichts tun'),
                ),
                const RadioListTile<PresenceAction>(
                  value: PresenceAction.notify,
                  title: Text('Benachrichtigen'),
                  subtitle: Text('Fragt per Benachrichtigung nach'),
                ),
                RadioListTile<PresenceAction>(
                  value: PresenceAction.auto,
                  title: Text(auto),
                  subtitle: Text(hint),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (picked == null || picked == current || !mounted) return;
    await _setAction(purpose, picked, (c) => change(c, picked));
  }

  static String _actionText(PresenceAction action, String auto) =>
      switch (action) {
        PresenceAction.off => 'Aus',
        PresenceAction.notify => 'Benachrichtigen',
        PresenceAction.auto => auto,
      };

  @override
  Widget build(BuildContext context) {
    final config = context.select((AppState s) => s.presence);
    final theme = Theme.of(context);
    final value = theme.textTheme.titleMedium;
    final status = _status;
    // Eingeschaltet, aber Android lässt es (nicht mehr) zu.
    final blocked = config.active && status != null && !status.permitted;
    final locationOff =
        config.active && status != null && status.permitted && !status.locationEnabled;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (blocked)
          ValueTile(
            leading: Icon(Icons.error_outline, color: theme.colorScheme.error),
            title: const Text('Standortberechtigung fehlt'),
            subtitle: Text('${_ios ? 'Der Arbeitsort wird' : 'Arbeitsort und '
                    'Arbeits-WLAN werden'} erst wieder erkannt, wenn der '
                'Standortzugriff auf $_always steht. Tippen zum Erteilen.'),
            onTap: () async {
              final purpose =
                  config.placeActive ? _Purpose.place : _Purpose.wifi;
              // Danach die Zone neu einrichten.
              if (await _ensurePermission(purpose)) await _reapply();
            },
          ),
        if (locationOff)
          ValueTile(
            leading: Icon(Icons.location_off_outlined,
                color: theme.colorScheme.error),
            title: const Text('Standort ist ausgeschaltet'),
            subtitle: Text(_ios
                ? 'Solange erkennt iOS den Arbeitsort nicht. Tippen, um die '
                    'Einstellungen zu öffnen.'
                : 'Solange erkennt Android weder den Arbeitsort noch den '
                    'Namen des WLANs. Tippen zum Einschalten.'),
            onTap: _service.openLocationSettings,
          ),
        ValueTile(
          leading: const Icon(Icons.place_outlined),
          title: const Text('Arbeitsort'),
          subtitle: Text(config.hasPlace
              ? '${config.address ?? formatPlace(config.latitude!, config.longitude!)} · '
                  'Radius ${formatRadius(config.radius)}'
              : 'Nicht festgelegt. Mit einem Arbeitsort kann die '
                  'Zeiterfassung beim Ankommen und Gehen von selbst starten '
                  'und enden – oder daran erinnern.'),
          onTap: () => _editPlace(config),
        ),
        if (config.hasPlace) ...[
          ValueTile(
            leading: const SizedBox(width: 24),
            title: const Text('Beim Betreten'),
            trailing: Text(_actionText(config.placeEnter, 'Automatisch starten'),
                style: value),
            onTap: () => _pickAction(
              title: 'Beim Betreten des Arbeitsorts',
              current: config.placeEnter,
              auto: 'Automatisch starten',
              hint: 'Startet die Zeiterfassung und weist darauf hin',
              purpose: _Purpose.place,
              change: (c, a) => c.placeEnter = a,
            ),
          ),
          ValueTile(
            leading: const SizedBox(width: 24),
            title: const Text('Beim Verlassen'),
            trailing: Text(_actionText(config.placeLeave, 'Automatisch beenden'),
                style: value),
            onTap: () => _pickAction(
              title: 'Beim Verlassen des Arbeitsorts',
              current: config.placeLeave,
              auto: 'Automatisch beenden',
              hint: 'Beendet die laufende Arbeitszeit (Feierabend) und weist '
                  'darauf hin',
              purpose: _Purpose.place,
              change: (c, a) => c.placeLeave = a,
            ),
          ),
        ],
        if (_service.wifiSupported)
          ValueTile(
          leading: const Icon(Icons.wifi),
          title: const Text('Arbeits-WLAN'),
          subtitle: Text(config.ssid ??
              'Nicht festgelegt. Mit einem Arbeits-WLAN gilt dasselbe beim '
                  'Verbinden und Trennen.'),
          onTap: () => _editWifi(config),
        ),
        if (_service.wifiSupported && config.hasWifi) ...[
          ValueTile(
            leading: const SizedBox(width: 24),
            title: const Text('Beim Verbinden'),
            trailing: Text(_actionText(config.wifiEnter, 'Automatisch starten'),
                style: value),
            onTap: () => _pickAction(
              title: 'Beim Verbinden mit dem Arbeits-WLAN',
              current: config.wifiEnter,
              auto: 'Automatisch starten',
              hint: 'Startet die Zeiterfassung und weist darauf hin',
              purpose: _Purpose.wifi,
              change: (c, a) => c.wifiEnter = a,
            ),
          ),
          ValueTile(
            leading: const SizedBox(width: 24),
            title: const Text('Beim Trennen'),
            subtitle: const Text('Bei geschlossener App fällt das Trennen '
                'erst nach einigen Minuten auf'),
            trailing: Text(_actionText(config.wifiLeave, 'Automatisch beenden'),
                style: value),
            onTap: () => _pickAction(
              title: 'Beim Trennen vom Arbeits-WLAN',
              current: config.wifiLeave,
              auto: 'Automatisch beenden',
              hint: 'Beendet die laufende Arbeitszeit (Feierabend) und weist '
                  'darauf hin',
              purpose: _Purpose.wifi,
              change: (c, a) => c.wifiLeave = a,
            ),
          ),
        ],
      ],
    );
  }
}

/// Erklärt vor der Frage des Systems, wofür der Standort gebraucht wird und
/// was mit den Daten geschieht.
class _PermissionDialog extends StatelessWidget {
  const _PermissionDialog({
    required this.purpose,
    required this.status,
    required this.ios,
  });

  final _Purpose purpose;
  final PresenceStatus status;

  /// Wortlaut und Ablauf der Systemdialoge unterscheiden sich.
  final bool ios;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final background = purpose == _Purpose.place || purpose == _Purpose.wifi;
    final (title, intro, points) = switch (purpose) {
      _Purpose.place => (
          'Standort für den Arbeitsort',
          'Damit AnTaTime merkt, wann du den Arbeitsort betrittst oder '
              'verlässt, braucht die App Zugriff auf den Standort – auch im '
              'Hintergrund, denn meist ist sie in dem Moment geschlossen.',
          [
            'Die Koordinaten des Arbeitsorts und der Radius bleiben auf '
                'diesem Gerät. Sie werden nicht synchronisiert, nicht '
                'exportiert und an niemanden übertragen – auch nicht an '
                'einen Sync-Server.',
            'Die Zone überwacht '
                '${ios ? 'iOS selbst' : 'Android selbst (über die Google-Play-Dienste)'} '
                'und meldet AnTaTime nur zwei Ereignisse: „betreten“ und '
                '„verlassen“.',
            'AnTaTime fragt deinen Standort dafür nicht laufend ab, zeichnet '
                'keinen Verlauf auf und speichert keine weiteren Orte.',
            'Mit dem Ereignis geschieht nur, was du einstellst: die '
                'Zeiterfassung starten bzw. beenden oder per Benachrichtigung '
                'nachfragen.',
          ],
        ),
      _Purpose.locate => (
          'Aktuellen Standort übernehmen',
          'Um deinen jetzigen Standort als Arbeitsort einzutragen, braucht '
              'AnTaTime einmal Zugriff auf den genauen Standort.',
          const [
            'Der Standort wird jetzt einmal bestimmt und in die Felder '
                'eingetragen – gespeichert erst, wenn du „Speichern“ wählst.',
            'Die Koordinaten bleiben auf diesem Gerät. Sie werden nicht '
                'synchronisiert, nicht exportiert und an niemanden übertragen.',
            'Du kannst die Koordinaten stattdessen auch von Hand eintragen – '
                'dann ist dafür keine Berechtigung nötig.',
          ],
        ),
      _Purpose.wifi => (
          'Standortberechtigung für das Arbeits-WLAN',
          'Android nennt Apps den Namen des verbundenen WLANs nur mit '
              'Standortberechtigung, weil sich aus WLAN-Namen auf den '
              'Aufenthaltsort schließen lässt. Damit AnTaTime das Arbeits-WLAN '
              'auch bei geschlossener App erkennt, ist der Zugriff im '
              'Hintergrund nötig.',
          const [
            'AnTaTime liest damit nur den Namen des gerade verbundenen WLANs '
                'und vergleicht ihn auf dem Gerät mit dem eingetragenen.',
            'Für das WLAN werden keine Koordinaten ermittelt oder gespeichert '
                'und kein Verlauf aufgezeichnet.',
            'Der Name des Arbeits-WLANs bleibt auf diesem Gerät. Er wird '
                'nicht synchronisiert, nicht exportiert und nicht übertragen.',
            'Der Standort des Geräts muss eingeschaltet sein, sonst gibt '
                'Android den Namen nicht heraus.',
          ],
        ),
      _Purpose.wifiName => (
          'Aktuelles WLAN übernehmen',
          'Android nennt Apps den Namen des verbundenen WLANs nur mit '
              'Standortberechtigung, weil sich aus WLAN-Namen auf den '
              'Aufenthaltsort schließen lässt.',
          const [
            'AnTaTime liest damit jetzt einmal den Namen des verbundenen '
                'WLANs und trägt ihn ein. Koordinaten werden dabei nicht '
                'ermittelt.',
            'Der Name bleibt auf diesem Gerät.',
            'Du kannst den Namen stattdessen auch von Hand eintragen – dann '
                'ist dafür keine Berechtigung nötig.',
          ],
        ),
    };
    final steps = ios
        ? [
            if (!status.fine)
              'iOS fragt gleich nach dem Standort: bitte „Beim Verwenden der '
                  'App erlauben“ wählen und „Genauer Standort“ eingeschaltet '
                  'lassen.',
            if (background && !status.background)
              '${status.fine ? 'iOS fragt gleich' : 'Danach fragt iOS'}, ob '
                  'der Zugriff auch im Hintergrund erlaubt sein soll: bitte '
                  '„Auf ‚Immer erlauben‘ ändern“ wählen. Erscheint die Frage '
                  'nicht, lässt sich „Immer“ in den Einstellungen unter '
                  'AnTaTime → Standort wählen.',
          ]
        : [
            if (!status.fine)
              'Android fragt gleich nach dem Standort: bitte „Genau“ und '
                  '„Bei Nutzung der App“ wählen.',
            if (background && !status.background)
              status.backgroundInSettings
                  ? '${status.fine ? 'Android öffnet gleich' : 'Danach öffnet Android'} '
                      'die Standortberechtigung in den Einstellungen: dort '
                      'bitte „Immer zulassen“ wählen und zurückkehren.'
                  : '${status.fine ? 'Android fragt gleich' : 'Danach fragt Android'} '
                      'nach dem Zugriff im Hintergrund: bitte „Immer '
                      'zulassen“ wählen.',
          ];
    return AlertDialog(
      title: Text(title),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(intro),
          const SizedBox(height: 12),
          Text('Wofür die Daten verwendet werden',
              style: theme.textTheme.titleSmall),
          for (final point in points)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('•  '),
                  Expanded(child: Text(point)),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Text('So geht es weiter', style: theme.textTheme.titleSmall),
          for (final step in steps)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(step),
            ),
          const SizedBox(height: 8),
          Text('Die Berechtigung lässt sich jederzeit in den '
              '${ios ? 'iOS' : 'Android'}-Einstellungen wieder entziehen.'),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Abbrechen')),
        FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Weiter')),
      ],
    );
  }
}

class _PlaceResult {
  const _PlaceResult(this.latitude, this.longitude, this.radius, this.address)
      : remove = false;
  const _PlaceResult.remove()
      : address = null,
        latitude = 0,
        longitude = 0,
        radius = 0,
        remove = true;

  final double latitude;
  final double longitude;
  final int radius;

  /// Adresse, zu der die Koordinaten gefunden wurden (nur zur Anzeige).
  final String? address;
  final bool remove;
}

/// Arbeitsort eingeben: über eine Adresse, vom aktuellen Standort oder als
/// Koordinaten von Hand, dazu der Radius der Zone.
class _PlaceDialog extends StatefulWidget {
  const _PlaceDialog({
    required this.current,
    required this.locate,
    required this.search,
    required this.provider,
  });

  final PresenceConfig current;

  /// Sucht die Koordinaten zu einer Adresse.
  final Future<List<PresenceAddress>> Function(String address) search;

  /// Wessen Ortsdienst die Adresse nachschlägt (für den Hinweis).
  final String provider;

  /// Bestimmt den aktuellen Standort (`null` = abgebrochen).
  final Future<PresenceLocation?> Function() locate;

  @override
  State<_PlaceDialog> createState() => _PlaceDialogState();
}

class _PlaceDialogState extends State<_PlaceDialog> {
  late final _latitude = TextEditingController(
      text: widget.current.hasPlace
          ? formatCoordinate(widget.current.latitude!)
          : '');
  late final _longitude = TextEditingController(
      text: widget.current.hasPlace
          ? formatCoordinate(widget.current.longitude!)
          : '');
  late final _radius =
      TextEditingController(text: '${widget.current.radius}');
  late final _address =
      TextEditingController(text: widget.current.address ?? '');

  /// Adresse, zu der die eingetragenen Koordinaten gehören.
  late String? _found = widget.current.address;

  /// Mehrere Treffer zur Auswahl.
  List<PresenceAddress> _matches = const [];
  bool _searching = false;
  bool _locating = false;

  /// Die Adresse wurde zuletzt getippt und noch nicht nachgeschlagen –
  /// „Speichern“ sucht dann erst die Koordinaten dazu.
  bool _addressEdited = false;
  String? _note;
  String? _error;

  @override
  void dispose() {
    _latitude.dispose();
    _longitude.dispose();
    _radius.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final text = _address.text.trim();
    if (text.isEmpty || _searching) return;
    setState(() {
      _searching = true;
      _error = null;
      _note = null;
      _matches = const [];
    });
    try {
      final found = await widget.search(text);
      if (!mounted) return;
      if (found.isEmpty) {
        _error = 'Zu dieser Adresse wurde nichts gefunden';
      } else if (found.length == 1) {
        _take(found.single);
      } else {
        _matches = found;
      }
    } on PresenceException catch (e) {
      _error = e.message;
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _take(PresenceAddress place) {
    _latitude.text = formatCoordinate(place.latitude);
    _longitude.text = formatCoordinate(place.longitude);
    _address.text = place.label;
    _found = place.label;
    _addressEdited = false;
    _matches = const [];
    _note = 'Koordinaten zur Adresse übernommen';
  }

  Future<void> _locate() async {
    setState(() {
      _locating = true;
      _error = null;
      _note = null;
    });
    try {
      final found = await widget.locate();
      if (!mounted) return;
      if (found != null) {
        _found = null;
        _addressEdited = false;
        _address.clear();
        _latitude.text = formatCoordinate(found.latitude);
        _longitude.text = formatCoordinate(found.longitude);
        _note = 'Standort übernommen (auf etwa '
            '${found.accuracy.round()} m genau)';
      }
    } on PresenceException catch (e) {
      _error = e.message;
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  /// Koordinaten von Hand geändert: Die Adresse passt nicht mehr dazu.
  void _coordinatesEdited() {
    _found = null;
    _addressEdited = false;
  }

  Future<void> _submit() async {
    // Nur eine Adresse eingetippt: erst nachschlagen. Bei genau einem
    // Treffer wird gleich gespeichert, sonst wartet der Dialog auf die
    // Auswahl bzw. zeigt den Fehler.
    if (_addressEdited && _address.text.trim().isNotEmpty) {
      if (_searching) return;
      await _search();
      if (!mounted || _addressEdited) return;
    }
    final lat = parseCoordinate(_latitude.text);
    final lng = parseCoordinate(_longitude.text);
    final radius = int.tryParse(_radius.text.trim());
    String? error;
    if (lat == null || lat.abs() > 90) {
      error = 'Breitengrad zwischen −90 und 90 eingeben, z. B. 52,52000';
    } else if (lng == null || lng.abs() > 180) {
      error = 'Längengrad zwischen −180 und 180 eingeben, z. B. 13,40500';
    } else if (radius == null ||
        radius < PresenceConfig.minRadius ||
        radius > PresenceConfig.maxRadius) {
      error = 'Radius zwischen ${PresenceConfig.minRadius} und '
          '${PresenceConfig.maxRadius} m eingeben';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, _PlaceResult(lat!, lng!, radius!, _found));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const decimal = TextInputType.numberWithOptions(signed: true, decimal: true);
    return AlertDialog(
      title: const Text('Arbeitsort'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Mittelpunkt und Radius der Zone, die als Arbeitsort '
              'gilt. Die Angaben bleiben auf diesem Gerät.'),
          const SizedBox(height: 12),
          TextField(
            controller: _address,
            keyboardType: TextInputType.streetAddress,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              labelText: 'Adresse',
              hintText: 'Straße Hausnummer, Ort',
              helperText: 'Zum Nachschlagen wird die Adresse an den '
                  'Ortsdienst von ${widget.provider} gesendet',
              helperMaxLines: 2,
              suffixIcon: _searching
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : IconButton(
                      icon: const Icon(Icons.search),
                      tooltip: 'Adresse suchen',
                      onPressed: _search,
                    ),
            ),
            // Geändert: Die bisherigen Koordinaten gehören nicht mehr dazu.
            onChanged: (_) {
              _found = null;
              _addressEdited = true;
            },
            onSubmitted: (_) => _search(),
          ),
          for (final match in _matches)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.place_outlined),
              title: Text(match.label),
              onTap: () => setState(() => _take(match)),
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _locating ? null : _locate,
            icon: _locating
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.my_location),
            label: const Text('Aktuellen Standort übernehmen'),
          ),
          if (_note != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_note!, style: theme.textTheme.bodySmall),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _latitude,
            keyboardType: decimal,
            onChanged: (_) => _coordinatesEdited(),
            decoration: const InputDecoration(
                labelText: 'Breitengrad', suffixText: '°'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _longitude,
            keyboardType: decimal,
            onChanged: (_) => _coordinatesEdited(),
            decoration: const InputDecoration(
                labelText: 'Längengrad', suffixText: '°'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _radius,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Radius',
              suffixText: 'm',
              helperText: 'Unter 100 m erkennt das Gerät die Zone oft nicht '
                  'zuverlässig',
              helperMaxLines: 2,
            ),
            onSubmitted: (_) => _submit(),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_error!,
                  style: TextStyle(color: theme.colorScheme.error)),
            ),
        ],
      ),
      actions: [
        if (widget.current.hasPlace)
          TextButton(
              onPressed: () =>
                  Navigator.pop(context, const _PlaceResult.remove()),
              child: const Text('Entfernen')),
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen')),
        FilledButton(onPressed: _submit, child: const Text('Speichern')),
      ],
    );
  }
}

class _WifiResult {
  const _WifiResult(this.ssid);

  /// `null` = Arbeits-WLAN entfernen.
  final String? ssid;
}

/// Arbeits-WLAN eingeben: Name von Hand oder vom verbundenen WLAN.
class _WifiDialog extends StatefulWidget {
  const _WifiDialog({required this.current, required this.detect});

  final String? current;

  /// Liest den Namen des verbundenen WLANs (`null` = keiner).
  final Future<String?> Function() detect;

  @override
  State<_WifiDialog> createState() => _WifiDialogState();
}

class _WifiDialogState extends State<_WifiDialog> {
  late final _name = TextEditingController(text: widget.current ?? '');
  bool _detecting = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _detect() async {
    setState(() {
      _detecting = true;
      _error = null;
    });
    try {
      final name = await widget.detect();
      if (mounted && name != null) _name.text = name;
    } finally {
      if (mounted) setState(() => _detecting = false);
    }
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Namen des WLANs eingeben');
      return;
    }
    Navigator.pop(context, _WifiResult(name));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Arbeits-WLAN'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Name (SSID) des WLANs am Arbeitsplatz, genau wie ihn '
              'das Gerät anzeigt – Groß- und Kleinschreibung zählen. Der '
              'Name bleibt auf diesem Gerät.'),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _detecting ? null : _detect,
            icon: _detecting
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.wifi_find),
            label: const Text('Verbundenes WLAN übernehmen'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
                labelText: 'Name des WLANs', errorText: _error),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        if (widget.current != null)
          TextButton(
              onPressed: () => Navigator.pop(context, const _WifiResult(null)),
              child: const Text('Entfernen')),
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen')),
        FilledButton(onPressed: _submit, child: const Text('Speichern')),
      ],
    );
  }
}
