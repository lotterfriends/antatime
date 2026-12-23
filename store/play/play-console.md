# Play Console – Angaben für AnTaTime (`de.antatime`)

Vorlagen zum Übernehmen in die Play Console. Die Dateien daneben:

| Datei | Wohin in der Console |
| --- | --- |
| `de-DE/title.txt`, `short-description.txt`, `full-description.txt` | Mehr Nutzer gewinnen → Store-Präsenz → Hauptstore-Eintrag |
| `icon-512.png`, `feature-graphic-1024x500.png`, `screenshots/*.png` | ebenda, Abschnitt „Grafiken“ (Screenshots unter „Smartphone“, höchstens 8; die nummerierten Dateien in dieser Reihenfolge. `screenshots/dunkel/` und `screenshots/weitere/` sind Alternativen zum Austauschen) |
| `foreground-service-demo.mp4` | bei einem Videodienst hochladen (z. B. YouTube, „nicht gelistet“); die Console nimmt nur einen Link |
| `location-demo.mp4` | ebenso hochladen; Link für die Erklärung zu den Standortberechtigungen (siehe unten) |
| `../../dist/antatime-<version>-play.aab` | Testen und veröffentlichen → Test → Interner/Geschlossener Test → Neuer Release |

## App-Inhalte

Zu finden unter **Richtlinien und Programme → App-Inhalte** (unten in der linken Leiste; alternativ über die Aufgabenliste „App einrichten“ im Dashboard).

| Erklärung | Angabe |
| --- | --- |
| Datenschutzerklärung | `https://antatime.de/datenschutz.html` |
| App-Zugriff | Alle Funktionen ohne besondere Zugriffsrechte verfügbar (kein Login) |
| Werbung | Nein, die App enthält keine Werbung |
| Altersfreigabe (Fragebogen) | Kategorie „Dienstprogramm, Produktivität, Kommunikation oder Sonstiges“; alle Fragen zu Gewalt, Sexualität, Sprache, Drogen, Glücksspiel: Nein; kein Austausch zwischen Nutzern, keine Standortfreigabe, keine Käufe |
| Zielgruppe | 18 Jahre und älter (Arbeitszeiterfassung; nicht an Kinder gerichtet) |
| Nachrichten-App | Nein |
| Gesundheits-Apps / Finanzfunktionen / Behörden-App | Nein / keine |
| Werbe-ID | Nein, die App verwendet keine Werbe-ID |

### Datensicherheit

- Erhebt oder teilt die App erforderliche Nutzerdatentypen? **Nein.**
  Begründung nach den Regeln von Google: Daten, die nur auf dem Gerät verarbeitet werden, zählen nicht als erhoben; Ende-zu-Ende-verschlüsselte Daten, die weder Entwickler noch Server lesen können, ebenfalls nicht. Die IP-Adresse wird nur kurzzeitig zum Schutz vor Überlastung verarbeitet.
- Falls die Console trotzdem Folgefragen stellt: Daten werden bei der Übertragung verschlüsselt: **Ja**. Nutzer können das Löschen ihrer Daten veranlassen: **Ja** (in der App: Einstellungen → Synchronisation → Synchronisation beenden → Auch auf dem Server löschen).
- Kontoerstellung: Die App hat **keine Konten**, die Frage zur Kontolöschung entfällt.

### Standortberechtigungen (`ACCESS_FINE_LOCATION`, `ACCESS_BACKGROUND_LOCATION`)

Seit den Funktionen „Arbeitsort“ und „Arbeits-WLAN“ verlangt die Console unter **App-Inhalte → Vertrauliche App-Berechtigungen → Standortberechtigungen** eine Erklärung samt Video; ohne sie wird ein Release mit `ACCESS_BACKGROUND_LOCATION` abgelehnt.

- Hauptzweck der App: Arbeitszeiterfassung.
- Funktion mit Standort im Hintergrund: automatischer Start/Stopp bzw. Erinnerung beim Betreten/Verlassen des Arbeitsorts (Geofence) und beim Verbinden/Trennen des Arbeits-WLANs.
- Video `location-demo.mp4` (bei einem Videodienst hochladen, Link eintragen; aufgenommen mit Version 1.15.1 der Play-Variante, 24 s – die Console erlaubt höchstens 30 –, englische Erklärzeilen): zeigt Einstellungen → „Arbeitsort und Arbeits-WLAN“ (Arbeitsort schon eingetragen) → Reaktion „Automatisch starten“ einschalten → **den Erklärdialog der App** („Standort für den Arbeitsort“, vor der Frage des Systems; die Einblendung übersetzt den Kernsatz wörtlich) → Systemdialoge → App geschlossen → Ankunft am Arbeitsort, Benachrichtigung „Zeiterfassung gestartet“. Der Dialog ist die von Google verlangte „auffällige Offenlegung“ (prominent disclosure).

Beschreibung (Englisch, zum Einfügen; die Console erlaubt höchstens 500 Zeichen, dieser Text hat 498). Die Console verlangt genau eine Funktion, die auch im Hinweis der App vorkommt – hier der Arbeitsort; die Prüfer sprechen meist kein Deutsch, deshalb steht der Kernsatz des Hinweises übersetzt dabei:

> Workplace detection: the user sets a workplace (geofence). When the device enters or leaves it, the app starts or stops time tracking or asks by notification, usually while the app is closed, so background location is needed. Off by default. The in-app disclosure (German) reads, translated: "AnTaTime uses location data to detect when you enter or leave your workplace and then start or stop time tracking or ask via notification – even when the app is closed or not in use." Data stays on device.

**Datensicherheit:** bleibt bei „keine Daten erhoben“ – Standort und WLAN-Name werden nur auf dem Gerät verarbeitet (nach Googles Regeln keine Erhebung). Die **Datenschutzerklärung** (`https://antatime.de/datenschutz.html`) muss die Funktion aber nennen: optionale Standortnutzung im Hintergrund, Zweck, Speicherung nur auf dem Gerät, Geofencing über die Google-Play-Dienste.

Im Fragebogen zur Altersfreigabe bleibt „keine Standortfreigabe“ richtig (der Standort wird mit niemandem geteilt).

### Kalender (`READ_CALENDAR`, `WRITE_CALENDAR`)

Für „Abwesenheiten im Kalender“ (standardmäßig aus) legt die App einen eigenen Kalender auf dem Gerät an. **Datensicherheit:** bleibt bei „keine Daten erhoben“ – die Termine schreibt die App nur in den Kalenderspeicher des Geräts, und sie liest nur ihren eigenen Kalender. Die Datenschutzerklärung nennt die Funktion.

### Hinweis auf Updates (In-App-Update-API)

Die Play-Variante fragt den Store auf dem Gerät, ob eine neuere Version bereitsteht, und startet auf „Aktualisieren“ dessen Update. Dafür ist in der Console nichts anzugeben. Ausprobieren lässt es sich nur mit einer aus dem Play Store installierten App (z. B. Interner Test bzw. „Interne App-Freigabe“ mit einem höheren `versionCode`); in lokal installierten Builds erscheint kein Hinweis.

### Dienste im Vordergrund (`FOREGROUND_SERVICE_SPECIAL_USE`)

Typ: **Sonstiges / Special use**. Videolink: Link zu `foreground-service-demo.mp4`.

Beschreibung (Englisch, zum Einfügen):

> AnTaTime is a working-time tracker. While time tracking is active, the app shows an ongoing notification with Start/Pause/Stop controls. If the user has enabled the optional end-to-end encrypted sync between their own devices, the foreground service (SyncKeepAliveService, bound to exactly this notification) keeps the app process and its WebSocket sync connection alive, so that pressing Start or Pause on another device (desktop, browser, second phone) is reflected in the notification immediately – the user sees the correct tracking state and elapsed time without opening the app.
>
> The service runs only while that notification is visible and only if sync is set up. It is user-initiated (the user starts tracking and enables sync), user-perceptible (the ongoing notification), and can be stopped at any time by ending tracking or by switching off Settings → Synchronisation → "Im Hintergrund synchronisieren".
>
> No other foreground service type fits: the task is not a one-off data transfer (dataSync), it is an open-ended real-time connection without Firebase/push infrastructure, because the server only ever sees end-to-end encrypted data and cannot send meaningful push messages. Deferring the work with WorkManager (which the app additionally uses every 15 minutes as a fallback) would leave the notification showing a wrong state (e.g. "running" although the user paused on their desktop) for up to 15 minutes.

## Geschlossener Test (Pflicht für neue private Entwicklerkonten)

1. Interner Test: AAB hochladen, selbst installieren und prüfen.
2. Geschlossener Test: mindestens 12 Tester per E-Mail-Liste oder Google-Gruppe einladen; sie müssen dem Test beitreten und 14 Tage ununterbrochen angemeldet bleiben.
3. Danach im Dashboard „Produktionszugriff beantragen“ und die Fragen zum Test beantworten.

## App-Signatur

Beim ersten Release unter „App-Signatur“ → „Anderen Schlüssel verwenden“ → „Schlüssel aus Java-Keystore exportieren und hochladen“ wählen und den vorhandenen Release-Key (Zertifikat `O=lotterfriends, CN=AnTaTime`) hochladen. Die Console zeigt dazu den genauen Befehl für das PEPK-Werkzeug an. Derselbe Schlüssel bleibt dann Upload-Schlüssel, `scripts/build_android.sh` signiert das AAB bereits damit.

## Automatischer Upload (GitHub Actions)

Bei jedem Tag `v*` lädt `.github/workflows/play-store.yml` das App Bundle mit den Versionshinweisen aus `de-DE/release-notes/<version>.txt` in den internen Test. Von dort geht es in der Console mit „Release übernehmen“ in den geschlossenen Test oder in die Produktion; derselbe Build lässt sich nicht ein zweites Mal hochladen.

Einmalig einrichten:

1. [Google Play Android Developer API](https://console.cloud.google.com/apis/library/androidpublisher.googleapis.com) in einem Google-Cloud-Projekt aktivieren (bei Bedarf dort ein neues Projekt anlegen, z. B. „antatime“).
2. Im selben Projekt unter [IAM & Verwaltung → Dienstkonten](https://console.cloud.google.com/iam-admin/serviceaccounts) ein Dienstkonto anlegen (z. B. `github-play-upload`), ohne Rollen in der Cloud.
3. Dienstkonto öffnen → Schlüssel → Schlüssel hinzufügen → Neuen Schlüssel erstellen → JSON. Die heruntergeladene Datei ist ein Passwort: nicht einchecken, nicht verschicken.
4. In der Play Console unter „Nutzer und Berechtigungen“ → „Neue Nutzer einladen“ die E-Mail-Adresse des Dienstkontos eintragen. Unter „App-Berechtigungen“ nur AnTaTime wählen und „App-Informationen ansehen“ sowie „Apps in Test-Tracks veröffentlichen“ erlauben. Ohne das Recht für die Produktion kann der Schlüssel nichts an alle Nutzer ausliefern.
5. Den Inhalt der JSON-Datei als [Repository-Secret](https://github.com/lotterfriends/antatime/settings/secrets/actions) `PLAY_SERVICE_ACCOUNT_JSON` anlegen und die Datei danach löschen.

Anderer Track: Repository-Variable `PLAY_TRACK` auf `alpha` (geschlossener Test) oder `beta` (offener Test) setzen. `production` geht auch, braucht aber zusätzlich das Produktionsrecht aus Schritt 4 und veröffentlicht dann jedes Tag sofort an alle.
