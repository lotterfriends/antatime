import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../sync/sync_crypto.dart';
import '../sync/sync_service.dart';
import 'value_tile.dart';

/// Einstellungen der optionalen Synchronisation zwischen Geräten.
class SyncTiles extends StatelessWidget {
  const SyncTiles({super.key});

  @override
  Widget build(BuildContext context) {
    final sync = context.read<AppState>().sync;
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final notice = sync.notice;
        return Column(
          children: [
            if (notice != null)
              ValueTile(
                leading: const Icon(Icons.info_outline),
                title: Text(notice),
                keepTrailing: true,
                trailing: IconButton(
                  tooltip: 'Ausblenden',
                  icon: const Icon(Icons.close),
                  onPressed: sync.clearNotice,
                ),
              ),
            if (!sync.enabled)
              ValueTile(
                leading: const Icon(Icons.sync_disabled),
                title: const Text('Geräte synchronisieren'),
                subtitle: const Text(
                    'Aus – die Daten bleiben nur auf diesem Gerät'),
                onTap: () => _setup(context, sync),
              )
            else ...[
              if (sync.problem case final problem?)
                ValueTile(
                  leading: Icon(Icons.error_outline,
                      color: Theme.of(context).colorScheme.error),
                  title: Text(problem.title),
                  subtitle: Text([
                    SyncService.wsUri(sync.url!).host,
                    sync.error ?? problem.text,
                  ].join(' · ')),
                  onTap: problem.isKey
                      ? () => _editServerKey(context, sync, edit: true)
                      : null,
                )
              else
                ValueTile(
                  leading: Icon(_statusIcon(sync.displayStatus)),
                  title: Text(_statusText(sync.displayStatus)),
                  subtitle: Text([
                    SyncService.wsUri(sync.url!).host,
                    if (sync.displayStatus == SyncStatus.offline &&
                        sync.error != null)
                      sync.error!,
                  ].join(' · ')),
                ),
              if (sync.clockWarning != null)
                ValueTile(
                  leading: const Icon(Icons.schedule),
                  title: const Text('Geräteuhr geht falsch'),
                  subtitle: Text(sync.clockWarning!),
                ),
              ValueTile(
                leading: const Icon(Icons.devices_outlined),
                title: const Text('Sync-Code anzeigen'),
                subtitle: const Text('Zum Einrichten weiterer Geräte'),
                onTap: () => _showCode(context, sync.code!),
              ),
              ValueTile(
                leading: const Icon(Icons.vpn_key_outlined),
                title: const Text('Server-Schlüssel'),
                subtitle: Text(sync.serverKey == null
                    ? 'Nicht eingetragen – nur nötig, wenn der Server eine '
                        'Anmeldung verlangt'
                    : 'Eingetragen'),
                onTap: () => _editServerKey(context, sync),
              ),
              if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
                const _BackgroundSyncTile(),
              ValueTile(
                leading: const Icon(Icons.link_off),
                title: const Text('Synchronisation beenden'),
                onTap: () => _disable(context, sync),
              ),
            ],
          ],
        );
      },
    );
  }

  static IconData _statusIcon(SyncStatus s) => switch (s) {
        SyncStatus.online || SyncStatus.otherTab => Icons.cloud_done_outlined,
        SyncStatus.connecting => Icons.cloud_sync_outlined,
        SyncStatus.offline || SyncStatus.off => Icons.cloud_off_outlined,
      };

  static String _statusText(SyncStatus s) => switch (s) {
        SyncStatus.online => 'Synchronisiert',
        SyncStatus.otherTab => 'Synchronisiert über einen anderen Tab',
        SyncStatus.connecting => 'Verbinde …',
        SyncStatus.offline => 'Offline – Änderungen werden später übertragen',
        SyncStatus.off => 'Aus',
      };

  Future<void> _setup(BuildContext context, SyncService sync) async {
    final result = await showDialog<_SetupResult>(
      context: context,
      builder: (_) => const _SetupDialog(),
    );
    if (result == null) return;
    await sync.enable(
        url: result.url,
        code: result.code,
        join: result.join,
        serverKey: result.serverKey);
    if (!result.join && context.mounted) {
      await _showCode(context, result.code, created: true);
    }
  }

  static Future<void> _showCode(BuildContext context, String code,
      {bool created = false}) {
    final sync = context.read<AppState>().sync;
    // Für diesen Code war der Server nicht erreichbar bzw. waren dort keine
    // Daten (vertippt?): Ein zweiter Versuch wechselt trotzdem.
    String? confirmedFor;
    return showDialog<void>(
      context: context,
      builder: (_) => _CodeDialog(
        title: created ? 'Sync eingerichtet' : 'Sync-Code',
        intro: 'Diesen Code auf weiteren Geräten unter '
            '„Geräte synchronisieren → Vorhandener Code“ eingeben:',
        editIntro: 'Code eines anderen Sync eingeben, um dieses Gerät damit '
            'zu verbinden. Die Daten werden zusammengeführt, bei '
            'Abweichungen gilt der Stand vom Server.',
        footer: 'Der Code ist der einzige Schlüssel zu deinen Daten: Sie '
            'werden damit auf dem Gerät verschlüsselt, der Server kann sie '
            'nicht lesen. Gib ihn nicht weiter – und bewahre ihn auf, ohne '
            'Code lassen sich die Daten nicht wiederherstellen.',
        label: 'Sync-Code',
        hint: 'XXXXX-XXXXX-XXXXX-XXXXX-XXXXX',
        copied: 'Code kopiert',
        current: SyncCrypto.formatCode(code),
        format: (text) {
          final c = SyncCrypto.normalizeCode(text);
          return c == null ? null : SyncCrypto.formatCode(c);
        },
        // Direkt nach dem Einrichten nur anzeigen.
        onSave: created
            ? null
            : (text) async {
                final next = SyncCrypto.normalizeCode(text);
                if (next == null) {
                  return 'Der Code hat ${SyncCrypto.codeLength} Zeichen';
                }
                final url = sync.url;
                if (next == sync.code || url == null) return null;
                if (confirmedFor != next) {
                  final check = await SyncService.check(
                      url: url, code: next, serverKey: sync.serverKey);
                  if (check.unreachable) {
                    confirmedFor = next;
                    return 'Der Server ist nicht erreichbar. Erneut auf '
                        '„Speichern“ tippen, um trotzdem zu wechseln.';
                  }
                  if (!check.ok) return check.message;
                  if (check.empty) {
                    confirmedFor = next;
                    return 'Unter diesem Code sind keine Daten gespeichert – '
                        'vertippt? Erneut auf „Speichern“ tippen, um dieses '
                        'Gerät trotzdem damit zu verbinden.';
                  }
                }
                await sync.enable(
                    url: url,
                    code: next,
                    join: true,
                    serverKey: sync.serverKey);
                return null;
              },
      ),
    );
  }

  /// Server-Schlüssel anzeigen, eintragen, ändern oder entfernen. Ohne
  /// Schlüssel (oder mit [edit]) direkt im Bearbeiten-Modus.
  static Future<void> _editServerKey(BuildContext context, SyncService sync,
      {bool edit = false}) {
    final current = sync.serverKey;
    return showDialog<void>(
      context: context,
      builder: (_) => _CodeDialog(
        title: 'Server-Schlüssel',
        intro: 'Manche Server nehmen nur Geräte an, die den Schlüssel des '
            'Servers kennen. Du bekommst ihn vom Betreiber. Er gilt nur für '
            'dieses Gerät und wird nicht synchronisiert.',
        label: 'Server-Schlüssel',
        hint: _serverKeyHint,
        copied: 'Server-Schlüssel kopiert',
        current: current == null ? null : ServerKey.format(current),
        startEditing: edit,
        format: (text) {
          final k = ServerKey.normalize(text);
          return k == null ? null : ServerKey.format(k);
        },
        onSave: (text) async {
          final key = ServerKey.normalize(text);
          if (key == null) return _serverKeyLengthError;
          // Auch unverändert: verbindet neu (z. B. nach einer Absage).
          await sync.setServerKey(key);
          return null;
        },
        onRemove: current == null ? null : () => sync.setServerKey(null),
      ),
    );
  }

  Future<void> _disable(BuildContext context, SyncService sync) async {
    final messenger = ScaffoldMessenger.of(context);
    final choice = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Synchronisation beenden?'),
        content: const Text(
            'Die Daten auf diesem Gerät bleiben erhalten.\n\n'
            'Optional können auch alle Daten auf dem Server gelöscht werden. '
            'Dann endet die Synchronisation auf allen Geräten und der Code '
            'ist nicht mehr verwendbar.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Abbrechen')),
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Auch auf dem Server löschen')),
          FilledButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Nur hier beenden')),
        ],
      ),
    );
    if (choice == null) return;
    final ok = await sync.disable(deleteRemote: choice);
    if (!ok) {
      messenger.showSnackBar(const SnackBar(
          content: Text('Keine Verbindung zum Server – nichts gelöscht.')));
    }
  }
}

class _SetupResult {
  const _SetupResult(this.url, this.code, this.join, this.serverKey);
  final String url;
  final String code;
  final bool join;
  final String? serverKey;
}

const _serverKeyHint = 'XXXX-XXXX-XXXX-…';
const _serverKeyLengthError =
    'Der Server-Schlüssel hat ${ServerKey.textLength} Zeichen';

/// Zeigt einen Code (Sync-Code, Server-Schlüssel) mit Kopieren-Knopf an.
/// Ein Klick auf den Code wechselt in den Bearbeiten-Modus (nur mit
/// [onSave]).
class _CodeDialog extends StatefulWidget {
  const _CodeDialog({
    required this.title,
    required this.intro,
    required this.label,
    required this.hint,
    required this.copied,
    required this.current,
    required this.format,
    this.editIntro,
    this.footer,
    this.startEditing = false,
    this.onSave,
    this.onRemove,
  });

  final String title;
  final String intro;

  /// Text über dem Eingabefeld (sonst [intro]).
  final String? editIntro;

  /// Hinweis unter dem Code (nur in der Anzeige).
  final String? footer;
  final String label;
  final String hint;

  /// Meldung nach dem Kopieren.
  final String copied;

  /// Formatierter Code; `null` = keiner, dann gleich bearbeiten.
  final String? current;

  /// Formatiert eine Eingabe, `null` = ungültig.
  final String? Function(String text) format;
  final bool startEditing;

  /// Speichert die Eingabe; gibt eine Fehlermeldung zurück oder `null`,
  /// dann schließt der Dialog.
  final Future<String?> Function(String text)? onSave;

  /// Entfernt den Code (Knopf nur im Bearbeiten-Modus).
  final Future<void> Function()? onRemove;

  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  late final _text = TextEditingController(text: widget.current ?? '');
  late bool _editing =
      widget.onSave != null && (widget.startEditing || widget.current == null);
  bool _busy = false;
  String? _error;

  /// Eigene Snackbar-Fläche über dem Dialog – die der App läge dahinter.
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _edit() {
    if (widget.onSave == null) return;
    _text.text = widget.current ?? '';
    setState(() {
      _editing = true;
      _error = null;
    });
  }

  /// Abbrechen: zurück zur Anzeige, ohne Code schließen.
  void _cancel() {
    if (widget.current == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        _editing = false;
        _error = null;
      });
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    await _run(() => widget.onSave!(_text.text));
  }

  Future<void> _remove() async {
    if (_busy) return;
    await _run(() async {
      await widget.onRemove!();
      return null;
    });
  }

  /// Führt [action] aus und schließt danach; eine Fehlermeldung (oder
  /// Ausnahme) bleibt am Feld stehen, der Dialog bleibt bedienbar.
  Future<void> _run(Future<String?> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      error = await action();
    } catch (e) {
      debugPrint('Code speichern: $e');
      error = 'Speichern fehlgeschlagen: $e';
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  /// Kopiert den Code (die Eingabe formatiert, falls gültig).
  Future<void> _copy() async {
    final raw = _editing ? _text.text.trim() : widget.current ?? '';
    final text = widget.format(raw) ?? raw;
    if (text.isEmpty) {
      setState(() => _error = 'Nichts zum Kopieren eingetragen');
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    _messenger.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(widget.copied)));
  }

  Widget _copyButton() => IconButton(
        tooltip: 'Kopieren',
        icon: const Icon(Icons.copy),
        onPressed: _copy,
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dialog = AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_editing ? widget.editIntro ?? widget.intro : widget.intro),
            const SizedBox(height: 16),
            if (_editing)
              TextField(
                controller: _text,
                autofocus: true,
                autocorrect: false,
                enabled: !_busy,
                minLines: 1,
                maxLines: 3,
                // Mehrzeilig nur zur Anzeige: Enter bestätigt.
                textInputAction: TextInputAction.done,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: widget.label,
                  hintText: widget.hint,
                  errorText: _error,
                  errorMaxLines: 4,
                  suffixIcon: _copyButton(),
                ),
                onSubmitted: (_) => _save(),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: Tooltip(
                      message: widget.onSave == null
                          ? ''
                          : 'Zum Bearbeiten klicken',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: widget.onSave == null ? null : _edit,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 8),
                          child: Text(
                            widget.current ?? '',
                            style: theme.textTheme.titleMedium?.copyWith(
                                fontFamily: 'monospace', letterSpacing: 1),
                          ),
                        ),
                      ),
                    ),
                  ),
                  _copyButton(),
                ],
              ),
            if (!_editing && widget.footer != null) ...[
              const SizedBox(height: 16),
              Text(widget.footer!, style: theme.textTheme.bodySmall),
            ],
          ],
        ),
      ),
      actions: _editing
          ? [
              TextButton(
                  onPressed: _busy ? null : _cancel,
                  child: const Text('Abbrechen')),
              if (widget.onRemove != null)
                TextButton(
                    onPressed: _busy ? null : _remove,
                    child: const Text('Entfernen')),
              FilledButton(
                onPressed: _busy ? null : _save,
                child: Text(_busy ? 'Prüfe …' : 'Speichern'),
              ),
            ]
          : [
              FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('OK')),
            ],
    );
    return ScaffoldMessenger(
      key: _messenger,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        // Die Tastatur berücksichtigt der Dialog selbst.
        resizeToAvoidBottomInset: false,
        body: Stack(
          children: [
            // Ein Klick neben den Dialog schließt ihn weiterhin.
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.pop(context),
              ),
            ),
            dialog,
          ],
        ),
      ),
    );
  }
}

class _SetupDialog extends StatefulWidget {
  const _SetupDialog();

  @override
  State<_SetupDialog> createState() => _SetupDialogState();
}

class _SetupDialogState extends State<_SetupDialog> {
  final _url = TextEditingController(text: SyncService.suggestedUrl);
  final _code = TextEditingController();
  final _key = TextEditingController();
  bool _join = false;
  String? _urlError;
  String? _codeError;
  String? _keyError;

  /// Meldung des Servers, die zu keinem Feld gehört (z. B. „Server ist voll“).
  String? _serverError;

  /// Die Verbindung wird gerade geprüft.
  bool _checking = false;

  /// Für diese Eingaben war der Server nicht erreichbar: Ein zweiter Versuch
  /// richtet trotzdem ein (der Abgleich beginnt dann später).
  String? _unreachableFor;

  @override
  void dispose() {
    _url.dispose();
    _code.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_checking) return;
    final url = _url.text.trim();
    String? urlError;
    if (url.isEmpty) {
      urlError = 'Bitte die Adresse des Servers angeben';
    } else {
      try {
        final u = SyncService.wsUri(url);
        if (u.host.isEmpty || !(u.scheme == 'ws' || u.scheme == 'wss')) {
          urlError = 'Ungültige Adresse';
        }
      } on FormatException {
        urlError = 'Ungültige Adresse';
      }
    }
    String? code;
    String? codeError;
    if (_join) {
      code = SyncCrypto.normalizeCode(_code.text);
      if (code == null) {
        codeError = 'Der Code hat ${SyncCrypto.codeLength} Zeichen';
      }
    } else {
      code = SyncCrypto.generateCode();
    }
    String? serverKey;
    String? keyError;
    if (_key.text.trim().isNotEmpty) {
      serverKey = ServerKey.normalize(_key.text);
      if (serverKey == null) keyError = _serverKeyLengthError;
    }
    setState(() {
      _urlError = urlError;
      _codeError = codeError;
      _keyError = keyError;
      _serverError = null;
    });
    if (urlError != null || codeError != null || keyError != null) return;
    final result = _SetupResult(url, code!, _join, serverKey);

    // Vor dem Einrichten fragen, ob der Server diesen Zugang annimmt – sonst
    // stünde die Absage (Server voll, Schlüssel) erst später in den
    // Einstellungen.
    final attempt = '$url|${_join ? code : ''}|$serverKey';
    if (_unreachableFor == attempt) {
      Navigator.pop(context, result);
      return;
    }
    setState(() => _checking = true);
    final check =
        await SyncService.check(url: url, code: code, serverKey: serverKey);
    if (!mounted) return;
    if (check.ok) {
      Navigator.pop(context, result);
      return;
    }
    setState(() {
      _checking = false;
      if (check.unreachable) {
        _unreachableFor = attempt;
        _serverError = 'Der Server ist nicht erreichbar. Bitte die Adresse '
            'prüfen – oder erneut auf „Verbinden“ tippen, um trotzdem '
            'einzurichten. Der Abgleich beginnt dann, sobald der Server '
            'erreichbar ist.';
      } else if (check.problem?.isKey ?? false) {
        _keyError = check.message;
      } else {
        _serverError = check.message;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Geräte synchronisieren'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
                'Arbeitszeiten, Abwesenheiten und Einstellungen werden '
                'Ende-zu-Ende-verschlüsselt über einen AnTaTime-Server '
                'zwischen deinen Geräten abgeglichen.'),
            const SizedBox(height: 16),
            TextField(
              controller: _url,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: 'Server',
                hintText: 'z. B. sync.example.org',
                errorText: _urlError,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _key,
              autocorrect: false,
              minLines: 1,
              maxLines: 3,
              // Mehrzeilig nur zur Anzeige: Enter bestätigt.
              textInputAction: TextInputAction.done,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: 'Server-Schlüssel (optional)',
                hintText: _serverKeyHint,
                helperText: 'Nur nötig, wenn der Server eine Anmeldung '
                    'verlangt',
                helperMaxLines: 2,
                errorText: _keyError,
                errorMaxLines: 4,
              ),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 16),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Neuer Code')),
                ButtonSegment(value: true, label: Text('Vorhandener Code')),
              ],
              selected: {_join},
              onSelectionChanged: (v) => setState(() => _join = v.first),
            ),
            const SizedBox(height: 12),
            if (_join) ...[
              TextField(
                controller: _code,
                autocorrect: false,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: 'Sync-Code',
                  hintText: 'XXXXX-XXXXX-XXXXX-XXXXX-XXXXX',
                  errorText: _codeError,
                ),
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 8),
              Text(
                'Die Daten werden zusammengeführt. Bei Abweichungen gilt '
                'der Stand vom Server.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ] else
              Text(
                'Es wird ein neuer Code erzeugt und alle Daten dieses Geräts '
                'werden hochgeladen.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (_serverError != null) ...[
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline,
                      size: 20, color: Theme.of(context).colorScheme.error),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _serverError!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.error),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen')),
        FilledButton(
          onPressed: _checking ? null : _submit,
          child: Text(_checking ? 'Prüfe …' : 'Verbinden'),
        ),
      ],
    );
  }
}

/// Android: Sync im Hintergrund, damit die Benachrichtigung Änderungen
/// anderer Geräte sofort zeigt (nur dieses Gerät).
class _BackgroundSyncTile extends StatelessWidget {
  const _BackgroundSyncTile();

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) => SettingSwitchTile(
        secondary: const Icon(Icons.sync_outlined),
        title: const Text('Im Hintergrund synchronisieren'),
        subtitle: const Text('Hält die Verbindung, solange die '
            'Benachrichtigung sichtbar ist, damit Start/Pause auf anderen '
            'Geräten sofort erscheint; sonst etwa alle 15 Minuten. '
            'Erhöht den Akkuverbrauch.'),
        value: state.backgroundSync,
        onChanged: state.setBackgroundSync,
      ),
    );
  }
}
